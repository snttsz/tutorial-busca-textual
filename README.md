# Tutorial PostgreSQL FTS (InfoQ) - Execucao Completa

Este projeto reproduz, de forma pratica, o tutorial do InfoQ:
https://www.infoq.com/br/articles/postgresql-fts/

Arquivo principal do tutorial:

- tutorial_postgresql_fts.sql

## O que foi feito na pratica

1. Criacao de schema isolado:

- schema fts_demo

2. Criacao de extensoes:

- unaccent
- pg_trgm

3. Criacao das tabelas:

- author
- post
- tag
- posts_tags

4. Carga de dados de exemplo:

- autores, tags e posts em ingles e frances

5. Construcoes e consultas FTS:

- documento bruto com string_agg e coalesce
- documento tsvector com to_tsvector
- consultas com to_tsquery (AND, OR e prefixo)

6. Idioma e acentuacao:

- configuracao fr (copia de french + unaccent + french_stem)
- validacao de busca sem acento

7. Ranking:

- setweight por campo
- ordenacao por ts_rank

8. Otimizacao:

- indice GIN funcional na tabela post
- materialized view search_index
- indice GIN em search_index.document

9. Fuzzy search:

- materialized view unique_lexeme com ts_stat
- indice trigram (gin_trgm_ops)
- busca por similaridade

10. Manutencao:

- refresh das materialized views

## Resultado da validacao

O script foi executado com sucesso usando ON_ERROR_STOP=1.

Comando de validacao:

- docker exec -i pg-fts-demo psql -v ON_ERROR_STOP=1 -U postgres -d fts_demo -f /tmp/tutorial_postgresql_fts.sql

Status final:

- Execucao concluida com codigo 0

## Como executar (Windows PowerShell)

1. Subir PostgreSQL:

   docker rm -f pg-fts-demo 2>$null
   docker run --name pg-fts-demo -e POSTGRES_PASSWORD=postgres -e POSTGRES_DB=fts_demo -p 5432:5432 -d postgres:16
2. Verificar prontidao do banco:

   docker exec pg-fts-demo pg_isready -U postgres -d fts_demo
3. Copiar e executar o script:

   docker cp .\tutorial_postgresql_fts.sql pg-fts-demo:/tmp/tutorial_postgresql_fts.sql
   docker exec -i pg-fts-demo psql -v ON_ERROR_STOP=1 -U postgres -d fts_demo -f /tmp/tutorial_postgresql_fts.sql
4. Acessar o banco (opcional):

   docker exec -it pg-fts-demo psql -U postgres -d fts_demo
5. Encerrar ambiente (opcional):

   docker rm -f pg-fts-demo
