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

-- Q08 [correlated subquery] Which publications are the newest in their own venue, including ties?
SELECT p.publication_id, p.title, p.venue_id, p.publication_year
FROM publication AS p
WHERE p.publication_year = (
    SELECT MAX(other.publication_year) FROM publication AS other
    WHERE other.venue_id = p.venue_id
)
ORDER BY p.venue_id, p.publication_id;

-- Q09 [nested subquery] Which books have an edition number above the average known edition?
SELECT p.publication_id, p.title, b.edition_number
FROM book AS b JOIN publication AS p ON p.publication_id = b.publication_id
WHERE b.edition_number > (SELECT AVG(edition_number) FROM book)
ORDER BY p.publication_id;

-- Q10 [NOT EXISTS] Which publications have no recorded link?
SELECT p.publication_id, p.title
FROM publication AS p
WHERE NOT EXISTS (
    SELECT 1 FROM publication_link AS l WHERE l.publication_id = p.publication_id
)
ORDER BY p.publication_id;

-- Q11 [set operation] Which authors have written a book, a journal article, or both?
SELECT pa.author_id FROM publication_author AS pa
JOIN book AS b ON b.publication_id = pa.publication_id
UNION
SELECT pa.author_id FROM publication_author AS pa
JOIN journal_article AS j ON j.publication_id = pa.publication_id
ORDER BY author_id;

-- Q12 [CTE] Which venues have more publications than the average across all venues?
WITH venue_totals AS (
    SELECT v.venue_id, v.venue_name, COUNT(p.publication_id) AS publication_count
    FROM venue AS v LEFT JOIN publication AS p ON p.venue_id = v.venue_id
    GROUP BY v.venue_id, v.venue_name
)
SELECT venue_id, venue_name, publication_count FROM venue_totals
WHERE publication_count > (SELECT AVG(publication_count) FROM venue_totals)
ORDER BY publication_count DESC, venue_id;

-- Q13 Which authors are credited on publication 1, in the original order?
SELECT pa.author_order, a.full_name
FROM publication_author AS pa JOIN author AS a ON a.author_id = pa.author_id
WHERE pa.publication_id = 1
ORDER BY pa.author_order;

-- Q14 Which journal articles were published from 2020 through 2022, with what volume and issue?
SELECT p.publication_id, p.title, p.publication_year, j.volume, j.issue
FROM journal_article AS j JOIN publication AS p ON p.publication_id = j.publication_id
WHERE p.publication_year BETWEEN 2020 AND 2022
ORDER BY p.publication_year, p.publication_id;

-- Q15 Which years have the most books, and how many books appeared in each year?
SELECT p.publication_year, COUNT(*) AS book_count
FROM book AS b JOIN publication AS p ON p.publication_id = b.publication_id
GROUP BY p.publication_year
ORDER BY book_count DESC, p.publication_year;
