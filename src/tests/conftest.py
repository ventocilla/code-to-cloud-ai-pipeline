import os

# Definido antes de qualquer import da aplicação. A porta 1 recusa conexão:
# os testes rodam como se o banco estivesse fora do ar.
os.environ["DATABASE_URL"] = "postgresql://teste:teste@127.0.0.1:1/teste"
os.environ["SECRET_KEY"] = "chave-de-teste"
