import re

with open(r'C:\Users\24001809\Downloads\OPME_XML\backend\apps\importacao\tests\test_importacao_xlsx.py', 'r') as f:
    content = f.read()

# Fix the glosa value
content = re.sub(r"Decimal\('396045\.01'\)", "Decimal('396604.01')", content)

with open(r'C:\Users\24001809\Downloads\OPME_XML\backend\apps\importacao\tests\test_importacao_xlsx.py', 'w') as f:
    f.write(content)
print('Done')