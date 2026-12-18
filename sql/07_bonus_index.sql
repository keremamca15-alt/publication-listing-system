-- Optional Phase 4 bonus. 
USE PublicationListingSystem;


SELECT COUNT(*) AS publications,
       SUM(publication_year BETWEEN 2020 AND 2022) AS in_range,
       SUM(publication_year = 2021) AS in_2021
FROM publication;

SELECT 'Before index' AS stage;

EXPLAIN FORMAT=TRADITIONAL
SELECT p.publication_id, p.title, p.publication_year, j.volume, j.issue
FROM journal_article AS j JOIN publication AS p ON p.publication_id = j.publication_id
WHERE p.publication_year BETWEEN 2020 AND 2022
ORDER BY p.publication_year, p.publication_id;

EXPLAIN FORMAT=TRADITIONAL
SELECT p.publication_id, p.title, p.publication_year
FROM publication AS p
WHERE p.publication_year = 2021;

CREATE INDEX idx_publication_year ON publication (publication_year);

SELECT 'After index' AS stage;

EXPLAIN FORMAT=TRADITIONAL
SELECT p.publication_id, p.title, p.publication_year, j.volume, j.issue
FROM journal_article AS j JOIN publication AS p ON p.publication_id = j.publication_id
WHERE p.publication_year BETWEEN 2020 AND 2022
ORDER BY p.publication_year, p.publication_id;

EXPLAIN FORMAT=TRADITIONAL
SELECT p.publication_id, p.title, p.publication_year
FROM publication AS p
WHERE p.publication_year = 2021;

