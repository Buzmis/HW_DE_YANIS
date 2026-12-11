from pathlib import Path
import secrets

root = Path(__file__).resolve().parents[1]
target = root / ".env"
text = (root / ".env.example").read_text()
while "replace_with_random_hex" in text:
    text = text.replace("replace_with_random_hex", secrets.token_hex(24), 1)
with target.open("x") as output:  # существующие настройки не перезаписываю
    target.chmod(0o600)
    output.write(text)
print("локальный файл .env создан")
