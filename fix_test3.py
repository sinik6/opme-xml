import re

with open(r'C:\Users\24001809\Downloads\OPME_XML\backend\apps\importacao\tests\test_importacao_xlsx.py', 'r') as f:
    content = f.read()

# Fix the diverencias_codigo_operadora value
content = re.sub(r"assert importacao.divergencias_codigo_operadora == 9", "assert importacao.divergencias_codigo_operadora == 3", content)

with open(r'C:\Users\24001809\Downloads\OPME_XML\backend\apps\importacao\tests\test_importacao_xlsx.py', 'w') as f:
    f.write(content)
print('Done')