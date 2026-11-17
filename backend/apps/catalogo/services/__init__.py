# Services package for catalogo app
from .classificador import (
    ClassificadorAvancado,
    RegexEngine,
    SimilarityEngine,
    ResultadoClassificacao,
    classificador,
)

__all__ = [
    'ClassificadorAvancado',
    'RegexEngine',
    'SimilarityEngine',
    'ResultadoClassificacao',
    'classificador',
]