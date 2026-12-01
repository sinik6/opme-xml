# Cross-origin isolation para o frontend: habilita skwasm multithread
# (SharedArrayBuffer) e remove o aviso de deprecation. Exige que TODOS os
# recursos do frontend sejam same-origin (fontes e engine são locais).
# Para reverter: remover os includes desta linha em default.conf.
add_header Cross-Origin-Opener-Policy "same-origin" always;
add_header Cross-Origin-Embedder-Policy "require-corp" always;
