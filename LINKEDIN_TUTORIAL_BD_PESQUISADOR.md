# Full Text Search no PostgreSQL aplicado a Pesquisadores e Produções

Preparei um tutorial prático de Full Text Search (FTS) no PostgreSQL usando um cenário acadêmico com tabelas de Pesquisadores e Produções.

Objetivo do tutorial:

- construir busca textual sem dependências externas
- suportar múltiplos idiomas
- lidar com acentuação
- ordenar resultados por relevância
- tratar erros de digitação

## Modelo de dados

Foram usadas 4 tabelas:

- pesquisador
- producao
- palavra_chave
- producoes_palavras_chave

A estratégia foi montar um documento de busca unindo:

- título da produção
- resumo da produção
- nome do pesquisador
- palavras-chave da produção

## O que o tutorial demonstra

1. Construção de documento de busca com agregação de texto
2. Conversão para tsvector
3. Consultas com to_tsquery e operador @@
4. Busca multi-idioma por linha (idioma::regconfig)
5. Configuração com unaccent para ignorar acentos
6. Ranking com setweight e ts_rank
7. Otimização com índice GIN
8. Materialized view para simplificar consulta e reindexação
9. Sugestão de termos para erro de digitação com pg_trgm

## Aprendizados práticos

- Nem sempre é necessário adicionar uma stack externa para busca textual.
- Em muitos cenários, PostgreSQL atende muito bem ao requisito de FTS.
- Com boa modelagem, ranking e indexação, o resultado fica rápido e consistente.

## Observação técnica

No índice funcional, usei configuração fixa no to_tsvector para compatibilidade com regras de imutabilidade em versões recentes do PostgreSQL.
As consultas principais continuam com suporte a idioma dinâmico no documento de busca.

## Arquivo SQL

Script completo:

- tutorial_bd_pesquisador_fts.sql

Se fizer sentido, eu publico uma parte 2 com:

- ponderação por recência
- estratégias para refresh incremental de materialized view
- exemplos de explain analyze para comparar performance
