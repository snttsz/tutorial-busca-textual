-- Tutorial FTS para LinkedIn
-- Banco: BD_PESQUISADOR
-- Usuario: postgres
-- Senha: qualquer_uma
-- Contexto: exemplo com Pesquisadores e Producoes

CREATE EXTENSION IF NOT EXISTS unaccent;
CREATE EXTENSION IF NOT EXISTS pg_trgm;

DROP SCHEMA IF EXISTS fts_pesquisa CASCADE;
CREATE SCHEMA fts_pesquisa;
SET search_path TO fts_pesquisa, public;

-- 1) Modelo de dados
CREATE TABLE pesquisador (
  id SERIAL PRIMARY KEY,
  nome TEXT NOT NULL
);

CREATE TABLE producao (
  id SERIAL PRIMARY KEY,
  titulo TEXT NOT NULL,
  resumo TEXT NOT NULL,
  pesquisador_id INT NOT NULL REFERENCES pesquisador(id),
  idioma TEXT NOT NULL DEFAULT 'portuguese',
  ano_publicacao INT NOT NULL
);

CREATE TABLE palavra_chave (
  id SERIAL PRIMARY KEY,
  nome TEXT NOT NULL
);

CREATE TABLE producoes_palavras_chave (
  producao_id INT NOT NULL REFERENCES producao(id),
  palavra_chave_id INT NOT NULL REFERENCES palavra_chave(id),
  PRIMARY KEY (producao_id, palavra_chave_id)
);

-- 2) Dados de exemplo
INSERT INTO pesquisador (id, nome)
VALUES
  (1, 'Ana Carvalho'),
  (2, 'Bruno Mendes'),
  (3, 'Claire Dupont');

INSERT INTO palavra_chave (id, nome)
VALUES
  (1, 'inteligencia-artificial'),
  (2, 'educacao'),
  (3, 'saude'),
  (4, 'machine-learning'),
  (5, 'histoire');

INSERT INTO producao (id, titulo, resumo, pesquisador_id, idioma, ano_publicacao)
VALUES
  (1, 'Aprendizado de Maquina na Educacao',
   'Estudo sobre modelos de recomendacao para trilhas adaptativas de aprendizagem',
   1, 'portuguese', 2024),
  (2, 'Direito a Privacidade em Dados de Saude',
   'Discussao sobre governanca, consentimento e anonimização de dados sensiveis',
   2, 'portuguese', 2023),
  (3, 'Deep Learning for Early Diagnosis',
   'Neural networks applied to early stage disease detection',
   2, 'english', 2025),
  (4, 'Il etait une fois l education numerique',
   'Analyse de parcours pedagogiques personnalises en milieu scolaire',
   3, 'french', 2022);

INSERT INTO producoes_palavras_chave (producao_id, palavra_chave_id)
VALUES
  (1, 1),
  (1, 2),
  (1, 4),
  (2, 3),
  (3, 4),
  (3, 3),
  (4, 2),
  (4, 5);

-- 3) Documento bruto para busca
SELECT pr.id,
       pr.titulo,
       pr.titulo || ' ' || pr.resumo || ' ' || p.nome || ' ' || COALESCE(string_agg(pc.nome, ' '), '') AS documento
FROM producao pr
JOIN pesquisador p ON p.id = pr.pesquisador_id
LEFT JOIN producoes_palavras_chave ppc ON ppc.producao_id = pr.id
LEFT JOIN palavra_chave pc ON pc.id = ppc.palavra_chave_id
GROUP BY pr.id, pr.titulo, pr.resumo, p.nome
ORDER BY pr.id;

-- 4) Documento em tsvector
SELECT pr.id,
       pr.titulo,
       to_tsvector(pr.idioma::regconfig, pr.titulo) ||
       to_tsvector(pr.idioma::regconfig, pr.resumo) ||
       to_tsvector('simple', p.nome) ||
       to_tsvector('simple', COALESCE(string_agg(pc.nome, ' '), '')) AS documento_tsv
FROM producao pr
JOIN pesquisador p ON p.id = pr.pesquisador_id
LEFT JOIN producoes_palavras_chave ppc ON ppc.producao_id = pr.id
LEFT JOIN palavra_chave pc ON pc.id = ppc.palavra_chave_id
GROUP BY pr.id, pr.titulo, pr.resumo, pr.idioma, p.nome
ORDER BY pr.id;

-- 5) Consultas FTS basicas
SELECT to_tsvector('portuguese', 'A pesquisa cientifica acelera a inovacao')
       @@ to_tsquery('portuguese', 'pesquisa & inovacao') AS fts_and;

SELECT to_tsvector('english', 'Neural models improve diagnosis quality')
       @@ to_tsquery('english', 'diagnos:*') AS fts_prefix;

-- 6) Busca no documento agregado
WITH indice AS (
  SELECT pr.id,
         pr.titulo,
         to_tsvector(pr.idioma::regconfig, pr.titulo) ||
         to_tsvector(pr.idioma::regconfig, pr.resumo) ||
         to_tsvector('simple', p.nome) ||
         to_tsvector('simple', COALESCE(string_agg(pc.nome, ' '), '')) AS doc
  FROM producao pr
  JOIN pesquisador p ON p.id = pr.pesquisador_id
  LEFT JOIN producoes_palavras_chave ppc ON ppc.producao_id = pr.id
  LEFT JOIN palavra_chave pc ON pc.id = ppc.palavra_chave_id
  GROUP BY pr.id, pr.titulo, pr.resumo, pr.idioma, p.nome
)
SELECT id, titulo
FROM indice
WHERE doc @@ to_tsquery('portuguese', 'aprendiz & educacao');

-- 7) Configuracao para remover acentos em portugues
DROP TEXT SEARCH CONFIGURATION IF EXISTS pt_unaccent CASCADE;
CREATE TEXT SEARCH CONFIGURATION pt_unaccent ( COPY = portuguese );
ALTER TEXT SEARCH CONFIGURATION pt_unaccent
  ALTER MAPPING FOR hword, hword_part, word
  WITH unaccent, portuguese_stem;

SELECT to_tsvector('portuguese', 'analisacao e educacao') AS sem_unaccent;
SELECT to_tsvector('pt_unaccent', 'analisacao e educacao') AS com_unaccent;
SELECT to_tsvector('pt_unaccent', 'informacao') @@ to_tsquery('pt_unaccent', 'informacao') AS acento_ok;

-- 8) Ranking com peso por campo
WITH indice AS (
  SELECT pr.id,
         pr.titulo,
         setweight(to_tsvector(pr.idioma::regconfig, pr.titulo), 'A') ||
         setweight(to_tsvector(pr.idioma::regconfig, pr.resumo), 'B') ||
         setweight(to_tsvector('simple', p.nome), 'C') ||
         setweight(to_tsvector('simple', COALESCE(string_agg(pc.nome, ' '), '')), 'A') AS doc
  FROM producao pr
  JOIN pesquisador p ON p.id = pr.pesquisador_id
  LEFT JOIN producoes_palavras_chave ppc ON ppc.producao_id = pr.id
  LEFT JOIN palavra_chave pc ON pc.id = ppc.palavra_chave_id
  GROUP BY pr.id, pr.titulo, pr.resumo, pr.idioma, p.nome
)
SELECT id,
       titulo,
       ts_rank(doc, to_tsquery('portuguese', 'educacao | aprendizado')) AS relevancia
FROM indice
WHERE doc @@ to_tsquery('portuguese', 'educacao | aprendizado')
ORDER BY relevancia DESC;

-- 9) Indice funcional GIN (configuracao fixa para manter imutabilidade)
CREATE INDEX idx_fts_producao
ON producao USING gin (
  (
    setweight(to_tsvector('portuguese', titulo), 'A') ||
    setweight(to_tsvector('portuguese', resumo), 'B')
  )
);

-- 10) Materialized view para simplificar consulta
DROP MATERIALIZED VIEW IF EXISTS search_index_producao;
CREATE MATERIALIZED VIEW search_index_producao AS
SELECT pr.id,
       pr.titulo,
       pr.ano_publicacao,
       setweight(to_tsvector(pr.idioma::regconfig, pr.titulo), 'A') ||
       setweight(to_tsvector(pr.idioma::regconfig, pr.resumo), 'B') ||
       setweight(to_tsvector('simple', p.nome), 'C') ||
       setweight(to_tsvector('simple', COALESCE(string_agg(pc.nome, ' '), '')), 'A') AS documento
FROM producao pr
JOIN pesquisador p ON p.id = pr.pesquisador_id
LEFT JOIN producoes_palavras_chave ppc ON ppc.producao_id = pr.id
LEFT JOIN palavra_chave pc ON pc.id = ppc.palavra_chave_id
GROUP BY pr.id, pr.titulo, pr.resumo, pr.idioma, pr.ano_publicacao, p.nome;

CREATE INDEX idx_fts_search_index_producao
ON search_index_producao USING gin (documento);

SELECT id,
       titulo,
       ts_rank(documento, to_tsquery('portuguese', 'educacao | aprendizado')) AS relevancia
FROM search_index_producao
WHERE documento @@ to_tsquery('portuguese', 'educacao | aprendizado')
ORDER BY relevancia DESC;

-- 11) Fuzzy search com trigram para sugerir correcao
DROP MATERIALIZED VIEW IF EXISTS unique_lexeme_producao;
CREATE MATERIALIZED VIEW unique_lexeme_producao AS
SELECT word
FROM ts_stat($$
  SELECT
    to_tsvector('simple', pr.titulo) ||
    to_tsvector('simple', pr.resumo) ||
    to_tsvector('simple', p.nome) ||
    to_tsvector('simple', COALESCE(string_agg(pc.nome, ' '), ''))
  FROM producao pr
  JOIN pesquisador p ON p.id = pr.pesquisador_id
  LEFT JOIN producoes_palavras_chave ppc ON ppc.producao_id = pr.id
  LEFT JOIN palavra_chave pc ON pc.id = ppc.palavra_chave_id
  GROUP BY pr.id, pr.titulo, pr.resumo, p.nome
$$);

CREATE INDEX idx_unique_lexeme_producao_trgm
ON unique_lexeme_producao USING gin (word gin_trgm_ops);

SELECT word,
       similarity(word, 'educasao') AS score
FROM unique_lexeme_producao
WHERE similarity(word, 'educasao') > 0.25
ORDER BY word <-> 'educasao'
LIMIT 5;

-- 12) Atualizacao de visoes materializadas
REFRESH MATERIALIZED VIEW search_index_producao;
REFRESH MATERIALIZED VIEW unique_lexeme_producao;
