-- Tutorial reproduzido de: https://www.infoq.com/br/articles/postgresql-fts/
-- Objetivo: demonstrar FTS no PostgreSQL com ranking, idiomas, acentos e fuzzy search.

DROP SCHEMA IF EXISTS fts_demo CASCADE;
CREATE SCHEMA fts_demo;
SET search_path TO fts_demo;

-- Extensoes utilizadas no tutorial.
CREATE EXTENSION IF NOT EXISTS unaccent;
CREATE EXTENSION IF NOT EXISTS pg_trgm;

-- Estrutura base de blog.
CREATE TABLE author(
  id SERIAL PRIMARY KEY,
  name TEXT NOT NULL
);

CREATE TABLE post(
  id SERIAL PRIMARY KEY,
  title TEXT NOT NULL,
  content TEXT NOT NULL,
  author_id INT NOT NULL REFERENCES author(id),
  language TEXT NOT NULL DEFAULT 'english'
);

CREATE TABLE tag(
  id SERIAL PRIMARY KEY,
  name TEXT NOT NULL
);

CREATE TABLE posts_tags(
  post_id INT NOT NULL REFERENCES post(id),
  tag_id INT NOT NULL REFERENCES tag(id),
  PRIMARY KEY (post_id, tag_id)
);

INSERT INTO author (id, name)
VALUES
  (1, 'Pete Graham'),
  (2, 'Rachid Belaid'),
  (3, 'Robert Berry');

INSERT INTO tag (id, name)
VALUES
  (1, 'scifi'),
  (2, 'politics'),
  (3, 'science');

INSERT INTO post (id, title, content, author_id, language)
VALUES
  (1, 'Endangered species', 'Pandas are an endangered species', 1, 'english'),
  (2, 'Freedom of Speech', 'Freedom of speech is a necessary right missing in many countries', 2, 'english'),
  (3, 'Star Wars vs Star Trek', 'Few words from a big fan', 3, 'english'),
  (4, 'il etait une fois', 'il etait une fois un hotel', 2, 'french');

INSERT INTO posts_tags (post_id, tag_id)
VALUES
  (1, 3),
  (2, 2),
  (3, 1),
  (4, 2);

-- 1) Documento textual bruto.
SELECT p.id,
       p.title,
       p.title || ' ' || p.content || ' ' || a.name || ' ' || COALESCE(string_agg(t.name, ' '), '') AS document
FROM post p
JOIN author a ON a.id = p.author_id
LEFT JOIN posts_tags pt ON pt.post_id = p.id
LEFT JOIN tag t ON t.id = pt.tag_id
GROUP BY p.id, p.title, p.content, a.name
ORDER BY p.id;

-- 2) Documento como tsvector.
SELECT p.id,
       p.title,
       to_tsvector(p.language::regconfig, p.title) ||
       to_tsvector(p.language::regconfig, p.content) ||
       to_tsvector('simple', a.name) ||
       to_tsvector('simple', COALESCE(string_agg(t.name, ' '), '')) AS document
FROM post p
JOIN author a ON a.id = p.author_id
LEFT JOIN posts_tags pt ON pt.post_id = p.id
LEFT JOIN tag t ON t.id = pt.tag_id
GROUP BY p.id, p.title, p.content, p.language, a.name
ORDER BY p.id;

-- 3) Consultas basicas com @@ e to_tsquery.
SELECT to_tsvector('If you can dream it, you can do it') @@ to_tsquery('dream') AS q1_match;
SELECT to_tsvector('It''s kind of fun to do the impossible') @@ to_tsquery('impossible') AS q2_match;
SELECT to_tsvector('If the facts don''t fit the theory, change the facts') @@ to_tsquery('fiction | theory') AS q3_match;
SELECT to_tsvector('If the facts don''t fit the theory, change the facts') @@ to_tsquery('theo:*') AS q4_prefix_match;

-- 4) Busca sobre o documento completo.
WITH p_search AS (
  SELECT p.id AS pid,
         p.title AS p_title,
         to_tsvector(p.language::regconfig, p.title) ||
         to_tsvector(p.language::regconfig, p.content) ||
         to_tsvector('simple', a.name) ||
         to_tsvector('simple', COALESCE(string_agg(t.name, ' '), '')) AS document
  FROM post p
  JOIN author a ON a.id = p.author_id
  LEFT JOIN posts_tags pt ON pt.post_id = p.id
  LEFT JOIN tag t ON t.id = pt.tag_id
  GROUP BY p.id, p.title, p.content, p.language, a.name
)
SELECT pid, p_title
FROM p_search
WHERE document @@ to_tsquery('english', 'Endangered & Species');

-- 5) Configuracao de idioma com suporte a acento (fr = french + unaccent).
DROP TEXT SEARCH CONFIGURATION IF EXISTS fr CASCADE;
CREATE TEXT SEARCH CONFIGURATION fr ( COPY = french );
ALTER TEXT SEARCH CONFIGURATION fr
  ALTER MAPPING FOR hword, hword_part, word
  WITH unaccent, french_stem;

SELECT to_tsvector('french', 'il etait une fois') AS french_default;
SELECT to_tsvector('fr', 'il etait une fois') AS french_unaccent_config;
SELECT to_tsvector('fr', 'Hotel') @@ to_tsquery('hotels') AS accent_insensitive_match;

-- 6) Ranking com setweight + ts_rank.
WITH p_search AS (
  SELECT p.id,
         p.title,
         setweight(to_tsvector(p.language::regconfig, p.title), 'A') ||
         setweight(to_tsvector(p.language::regconfig, p.content), 'B') ||
         setweight(to_tsvector('simple', a.name), 'C') ||
         setweight(to_tsvector('simple', COALESCE(string_agg(t.name, ' '), '')), 'B') AS document
  FROM post p
  JOIN author a ON a.id = p.author_id
  LEFT JOIN posts_tags pt ON pt.post_id = p.id
  LEFT JOIN tag t ON t.id = pt.tag_id
  GROUP BY p.id, p.title, p.content, p.language, a.name
)
SELECT id, title,
       ts_rank(document, to_tsquery('english', 'Endangered & Species')) AS rank
FROM p_search
WHERE document @@ to_tsquery('english', 'Endangered & Species')
ORDER BY rank DESC;

-- 7) Indice funcional GIN para FTS direto na tabela post.
-- Nota: em versoes recentes, usar language::regconfig em indice funcional
-- pode falhar por regra de imutabilidade. Aqui usamos configuracao fixa.
CREATE INDEX idx_fts_post
ON post USING gin (
  (
    setweight(to_tsvector('english', title), 'A') ||
    setweight(to_tsvector('english', content), 'B')
  )
);

-- 8) Materialized view para busca e indice GIN.
DROP MATERIALIZED VIEW IF EXISTS search_index;
CREATE MATERIALIZED VIEW search_index AS
SELECT p.id,
       p.title,
       setweight(to_tsvector(p.language::regconfig, p.title), 'A') ||
       setweight(to_tsvector(p.language::regconfig, p.content), 'B') ||
       setweight(to_tsvector('simple', a.name), 'C') ||
       setweight(to_tsvector('simple', COALESCE(string_agg(t.name, ' '), '')), 'A') AS document
FROM post p
JOIN author a ON a.id = p.author_id
LEFT JOIN posts_tags pt ON pt.post_id = p.id
LEFT JOIN tag t ON t.id = pt.tag_id
GROUP BY p.id, p.title, p.content, p.language, a.name;

CREATE INDEX idx_fts_search ON search_index USING gin (document);

SELECT id AS post_id, title,
       ts_rank(document, to_tsquery('english', 'Endangered & Species')) AS rank
FROM search_index
WHERE document @@ to_tsquery('english', 'Endangered & Species')
ORDER BY rank DESC;

-- 9) Fuzzy search (erros de ortografia) com trigrama.
DROP MATERIALIZED VIEW IF EXISTS unique_lexeme;
CREATE MATERIALIZED VIEW unique_lexeme AS
SELECT word
FROM ts_stat($$
  SELECT
    to_tsvector('simple', p.title) ||
    to_tsvector('simple', p.content) ||
    to_tsvector('simple', a.name) ||
    to_tsvector('simple', COALESCE(string_agg(t.name, ' '), ''))
  FROM post p
  JOIN author a ON a.id = p.author_id
  LEFT JOIN posts_tags pt ON pt.post_id = p.id
  LEFT JOIN tag t ON t.id = pt.tag_id
  GROUP BY p.id, p.title, p.content, a.name
$$);

CREATE INDEX words_idx ON unique_lexeme USING gin (word gin_trgm_ops);

SELECT word,
       similarity(word, 'samething') AS sim
FROM unique_lexeme
WHERE similarity(word, 'samething') > 0.5
ORDER BY word <-> 'samething'
LIMIT 5;

-- 10) Exemplo de refresh de materialized views.
REFRESH MATERIALIZED VIEW search_index;
REFRESH MATERIALIZED VIEW unique_lexeme;
