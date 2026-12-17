USE PublicationListingSystem;

-- Q01 [multi-table join] Which publications have the assigned keyword 'SQL'?
SELECT p.publication_id, p.title, p.publication_year
FROM keyword AS k
JOIN publication_keyword AS pk ON pk.keyword_id = k.keyword_id
JOIN publication AS p ON p.publication_id = pk.publication_id
WHERE k.keyword_text = 'SQL'
ORDER BY p.publication_id;

-- Q02 [multi-table join] Which publications did author 1 write, and in which position?
SELECT p.publication_id, p.title, pa.author_order
FROM author AS a
JOIN publication_author AS pa ON pa.author_id = a.author_id
JOIN publication AS p ON p.publication_id = pa.publication_id
WHERE a.author_id = 1
ORDER BY p.publication_id;

-- Q03 [multi-table join] Which distinct publications have an author currently at institution 1?
SELECT DISTINCT p.publication_id, p.title
FROM institution AS i
JOIN author AS a ON a.institution_id = i.institution_id
JOIN publication_author AS pa ON pa.author_id = a.author_id
JOIN publication AS p ON p.publication_id = pa.publication_id
WHERE i.institution_id = 1
ORDER BY p.publication_id;

-- Q04 [outer join] What is each author's current institution, including independent authors?
SELECT a.author_id, a.full_name, i.institution_name
FROM author AS a
LEFT JOIN institution AS i ON i.institution_id = a.institution_id
ORDER BY a.author_id;

-- Q05 [outer join] How many links does each publication have, including zero?
SELECT p.publication_id, p.title, COUNT(l.link_no) AS link_count
FROM publication AS p
LEFT JOIN publication_link AS l ON l.publication_id = p.publication_id
GROUP BY p.publication_id, p.title
ORDER BY p.publication_id;

-- Q06 [GROUP BY / HAVING] Which publications have at least three authors?
SELECT p.publication_id, p.title, COUNT(*) AS author_count
FROM publication AS p
JOIN publication_author AS pa ON pa.publication_id = p.publication_id
GROUP BY p.publication_id, p.title
HAVING COUNT(*) >= 3
ORDER BY author_count DESC, p.publication_id;

-- Q07 [GROUP BY / HAVING] Which keywords are assigned to at least five publications?
SELECT k.keyword_id, k.keyword_text, COUNT(*) AS publication_count
FROM keyword AS k
JOIN publication_keyword AS pk ON pk.keyword_id = k.keyword_id
GROUP BY k.keyword_id, k.keyword_text
HAVING COUNT(*) >= 5
ORDER BY publication_count DESC, k.keyword_id;
