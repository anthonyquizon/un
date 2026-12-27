# Assumes BQN in _ref
# TODO automatically download BQN to _ref

gl   ← ⊑¨¨3↓•Type∘⊢´¨⊸⊔•primitives
comp ← gl •Import "../_ref/BQN/src/c.bqn"
eu   ←    •Import "../_ref/BQN/src/eu.bqn"

opts←⟨1⊑¨•primitives,{𝕊:0¨𝕩},⟨⟩,⟨⟩⟩

s←"1+1"
•Out¨s Eu˜ opts Comp s
