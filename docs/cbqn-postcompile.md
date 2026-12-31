# CBQN `•ReBQN` `PostCompile` Patch Notes

[Chat log](https://github.com/anthonyquizon/CBQN/issues/1)

Design notes and PR checklist for adding a `PostCompile` hook to CBQN's `•ReBQN`, based on the `patch-debug` prototype ([compare](https://github.com/dzaima/CBQN/compare/develop...anthonyquizon:CBQN:patch-debug)) and discussion with dzaima and Marshall.

## Context & Takeaways

- **`•CompObj` is not viable:** It is an internal bootstrap hack (`-DNATIVE_COMPILER` only) and mutates the compiler globally.
- **Bytecode stability:** Marshall noted bytecode format is unlikely to break backwards compatibility (gaps were left for future opcodes, and explainer/VM docs depend on it).
- **`•ReBQN` `PostCompile` hook:** dzaima is open to exposing a `PostCompile` field on `•ReBQN` at roughly the current level of unsafety (since `vm.c` `compileBlock` already checks a fair bit and CBQN IR will eventually replace this).

## Implementation Notes for Upstreaming

### 1. Use a dedicated `re_postcomp` slot (like `re_remap`)

Currently `patch-debug` wraps `d.a[re_compFn]` in a fork (`m_fork(m_nfn(postcompWDesc, bi_N), inc(post), d.a[re_compFn])`) in `src/builtins/sysfn.c`. Moving it to its own `re_postcomp` slot in `src/vm/load.h` / `src/vm/load.c` avoids several edge cases:

- **Preserved when `primitives` is set:** In `init_comp` (`src/vm/load.c`), a nested `•ReBQN {primitives⇐...}` replaces `new_re[re_compFn] = c1(load_compgen, rb)`, which currently silently drops `PostCompile`.
- **Blocking recursive `PostCompile`:** Mirrors `re_remap` in `init_comp`:
  - Inherit `prev_re[re_postcomp]` if `postcompile` is not provided.
  - Throw `"•ReBQN: Recursive postcompile not supported"` if both `prev_re[re_postcomp]` and a new `postcompile` are set (currently the fork approach silently chains them, which dzaima noted would break badly).
- **Cleaner interaction with `Remap` and `sourceMap`:** Calling `re_postcomp` directly in `bqn_comp` (`src/vm/load.c`) after `c2G(o[re_compFn], args, code)`:
  - Eliminates `postcompWDesc` and the fork.
  - Runs after `COMPS_CREF(sourceMap) = bi_N`, so errors thrown inside `PostCompile` aren't formatted through a remapper's source map.
  - Lets us deliberately choose whether `PostCompile` runs before or after `hasMap` remaps `inds`:
    - Before `hasMap`: `PostCompile` sees remapped `code` and indices into `code` (consistent with `tok`'s `t0`/`t1`), and any inserted bytecode gets auto-mapped back to `source`.
    - After `hasMap`: `PostCompile` sees original `source` and `s‿e` indices directly into `source` (matching CBQN stacktraces), though note `tok`'s `t0`/`t1` are not remapped by `hasMap`.
- **Minimal crash-proofing on return value:** `bqn_comp` currently calls `IGetU(comp, 4)` unconditionally before `load_buildBlock` checks item count, and neither checks `isArr(comp) && RNK(comp)==1`. Adding a basic shape/length check right after `PostCompile` returns prevents trivial segfaults without needing full bytecode validation.

### 2. Interface: `𝕩` and `𝕨` (comparison with `Remap`)

- **Keep `𝕩` as the plain 6-element compiler tuple** (`⟨bc, const, blk, bdy, s‿e, tok⟩`): preserves `comp → comp` symmetry (`⊢` is a valid no-op) and matches `c.bqn`'s output directly. Note that `c.bqn`'s output does **not** contain the source string itself (only `s‿e` and token index offsets).
- **Original `args` before `Remap` modifies `COMPS_CREF(args)`:**
  - `•args` is resolved at compile time inside `sys_c1` (`src/builtins/sysfn.c`) *during* `re_compFn` and baked into `const`, so `PostCompile` cannot replace `•args` like `Remap` does.
  - Per dzaima's example (`f←•ReBQN{Remap⇐{args⇐𝕨∾"!"} ⋄ PostCompile⇐{•Show 𝕨⋄𝕩}} ⋄ ⟨".","","hello"⟩ F "•args"` → shows `"hello"`, returns `"hello!"`), `PostCompile` should receive the **original** passed-in `args` (`state->a[2]`), not the `Remap`-modified `COMPS_CREF(args)`.
  - Implementation detail: `bqn_comp` currently does `ptr_dec(state)` right after `Remap`, so keep `state->a[2]` alive until after `PostCompile`.
- **Metadata gap (`path`, `name`, `source`) for `•Import`:**
  - If `𝕨` is only `args`, there is no clean way to get `path`/`name` for files compiled via `•Import` (`import_c1` calls `bqn_execFileRe(path, emptySVec(), re)` in C), and `source` would require a hacky passthrough `Remap`. Overriding `•Import` & co to tunnel `path` through `args` and strip it in `Remap` is messy since it requires reimplementing path resolution (and caching).
  - Dzaima acknowledged this is a gap for `Remap` too and could definitely be useful.
  - Candidate `𝕨` shapes for `PostCompile`:
    - Namespace `{path, name, args, source}` (clean, extensible, consistent with `•ReBQN`/`Remap`; ~5 lines of C with `m_nnsDesc`/`m_nns`).
    - List `⟨path, name, args, source⟩` or `source‿⟨path, name, args⟩`.
  - Use `@` rather than `""` for absent `path`/`name` (`bi_N`), matching CBQN conventions elsewhere (e.g. `•file.path`, `•ReBQN` `𝕨`).

### 3. Compiler state re-entrancy caveat

`comps_push` (`src/vm/load.c`) stores compilation state in a single global `comps_curr` with `assert(comps_curr == NULL)`. Calling `•BQN`, `•Import`, or another `•ReBQN` *from inside* `PostCompile` (or `Remap`) will assert in debug builds or corrupt/leak `comps_curr` in release builds.

- For `un.bqn`: perform all `•Import`s and setup outside `PostCompile`.

### 4. Validation notes

- CBQN's `compileBlock` (`src/vm/vm.c`) already validates a fair amount (stack underflow, `RETN`/`RETD` stack height, `DFND` bounds/uniqueness, etc.), so exhaustive C-side verification isn't needed.
- If doing validation on the BQN side, the trickiest/most important thing to check is that `VARO`/`VARM`/`VARU` `(depth, index)` pairs stay in-bounds across the enclosing `DFND` chain.
