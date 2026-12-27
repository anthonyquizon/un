gl←⊑¨¨3↓•Type∘⊢´¨⊸⊔•primitives
comp←gl •Import "src/c.bqn"
opts←⟨1⊑¨•primitives,{𝕊:0¨𝕩},⟨⟩,⟨⟩⟩

Post ← { 𝕨𝕊𝕩: 
  •Out "  hook 𝕨=" ∾ (•Fmt 𝕨) ∾ "  items="∾•Fmt≠𝕩 ⋄ 𝕩

}
Wrapped ← {opts Wrapped src: src Post opts Comp src}
@ •CompObj wrapped 
re ← •ReBQN {repl⇐"none"}     # captures the wrapped compiler
Re "•Import ""examples/eu.bqn"""
