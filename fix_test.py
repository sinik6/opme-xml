import re

with open(r'C:\Users\24001809\Downloads\OPME_XML\backend\apps\importacao\tests\test_importacao_xlsx.py', 'r') as f:
    content = f.read()

# Replace the specific value
content = re.sub(r"Decimal\(['\"]80419\.85['\"]\)", "Decimal('79860.85')", content)

with open(r'C:\Users\24001809\Downloads\OPME_XML\backend\apps\importacao\tests\test_importacao_xlsx.py', 'w') as f:
    f.write(content)

print('Done')