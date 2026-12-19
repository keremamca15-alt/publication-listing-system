-- Project 9.13 | Phase 2 normalization example

DROP SCHEMA IF EXISTS publication_normalization_demo;
CREATE SCHEMA publication_normalization_demo DEFAULT CHARACTER SET utf8mb4;
USE publication_normalization_demo;

CREATE TABLE publication_author_flat (
    publication_id INT NOT NULL,
    title VARCHAR(255) NOT NULL,
    publication_year SMALLINT NOT NULL,
    venue_id INT NOT NULL,
    venue_name VARCHAR(200) NOT NULL,
    author_id INT NOT NULL,
    full_name VARCHAR(150) NOT NULL,
    author_order INT NOT NULL,
    PRIMARY KEY (publication_id, author_id),
    UNIQUE (publication_id, author_order)
) ENGINE = InnoDB;

INSERT INTO publication_author_flat (
    publication_id, title, publication_year, venue_id, venue_name,
    author_id, full_name, author_order
)
VALUES
    (101, 'Indexing Methods', 2024, 10, 'Computing Journal', 1, 'Ada Yilmaz', 1),
    (101, 'Indexing Methods', 2024, 10, 'Computing Journal', 2, 'Deniz Kaya', 2),
    (102, 'Query Optimization', 2025, 10, 'Computing Journal', 2, 'Deniz Kaya', 1),
    (102, 'Query Optimization', 2025, 10, 'Computing Journal', 3, 'Ece Demir', 2),
    (103, 'Relational Design Patterns', 2023, 20, 'Northfield Press', 4, 'Mert Aydin', 1),
    (103, 'Relational Design Patterns', 2023, 20, 'Northfield Press', 1, 'Ada Yilmaz', 2),
    (103, 'Relational Design Patterns', 2023, 20, 'Northfield Press', 5, 'Selin Arslan', 3),
    (104, 'Transaction Scheduling', 2024, 30, 'Journal of Data Systems', 6, 'Can Koc', 1),
    (104, 'Transaction Scheduling', 2024, 30, 'Journal of Data Systems', 3, 'Ece Demir', 2),
    (105, 'Database Fundamentals', 2022, 40, 'Cedar Academic Press', 5, 'Selin Arslan', 1),
    (105, 'Database Fundamentals', 2022, 40, 'Cedar Academic Press', 7, 'Elif Sen', 2),
    (106, 'Efficient Join Strategies', 2025, 30, 'Journal of Data Systems', 2, 'Deniz Kaya', 1),
    (106, 'Efficient Join Strategies', 2025, 30, 'Journal of Data Systems', 6, 'Can Koc', 2),
    (107, 'Introduction to Data Modeling', 2023, 20, 'Northfield Press', 8, 'Arda Celik', 1),
    (107, 'Introduction to Data Modeling', 2023, 20, 'Northfield Press', 4, 'Mert Aydin', 2),
    (108, 'Keyword Search in Catalogs', 2026, 10, 'Computing Journal', 7, 'Elif Sen', 1),
    (108, 'Keyword Search in Catalogs', 2026, 10, 'Computing Journal', 8, 'Arda Celik', 2),
    (109, 'Practical SQL Design', 2024, 40, 'Cedar Academic Press', 3, 'Ece Demir', 1),
    (109, 'Practical SQL Design', 2024, 40, 'Cedar Academic Press', 4, 'Mert Aydin', 2),
    (110, 'Evaluating Query Plans', 2026, 30, 'Journal of Data Systems', 1, 'Ada Yilmaz', 1);

CREATE TABLE venue (
    venue_id INT NOT NULL,
    venue_name VARCHAR(200) NOT NULL,
    PRIMARY KEY (venue_id)
) ENGINE = InnoDB;

CREATE TABLE author (
    author_id INT NOT NULL,
    full_name VARCHAR(150) NOT NULL,
    PRIMARY KEY (author_id)
) ENGINE = InnoDB;

CREATE TABLE publication (
    publication_id INT NOT NULL,
    title VARCHAR(255) NOT NULL,
    publication_year SMALLINT NOT NULL,
    venue_id INT NOT NULL,
    PRIMARY KEY (publication_id),
    FOREIGN KEY (venue_id) REFERENCES venue (venue_id)
) ENGINE = InnoDB;

CREATE TABLE publication_author (
    publication_id INT NOT NULL,
    author_id INT NOT NULL,
    author_order INT NOT NULL,
    PRIMARY KEY (publication_id, author_id),
    CONSTRAINT uq_publication_author_order UNIQUE (publication_id, author_order),
    FOREIGN KEY (publication_id) REFERENCES publication (publication_id),
    FOREIGN KEY (author_id) REFERENCES author (author_id)
) ENGINE = InnoDB;

INSERT INTO venue (venue_id, venue_name)
SELECT DISTINCT venue_id, venue_name
FROM publication_author_flat;

INSERT INTO author (author_id, full_name)
SELECT DISTINCT author_id, full_name
FROM publication_author_flat;

INSERT INTO publication (publication_id, title, publication_year, venue_id)
SELECT DISTINCT publication_id, title, publication_year, venue_id
FROM publication_author_flat;

INSERT INTO publication_author (publication_id, author_id, author_order)
SELECT DISTINCT publication_id, author_id, author_order
FROM publication_author_flat;

SELECT
    (SELECT COUNT(*) FROM publication_author_flat) AS flat_rows,
    COUNT(*) AS reconstructed_rows,
    COUNT(f.publication_id) AS matching_rows
FROM publication_author AS pa
JOIN publication AS p ON p.publication_id = pa.publication_id
JOIN author AS a ON a.author_id = pa.author_id
JOIN venue AS v ON v.venue_id = p.venue_id
LEFT JOIN publication_author_flat AS f
    ON f.publication_id = p.publication_id
    AND f.title = p.title
    AND f.publication_year = p.publication_year
    AND f.venue_id = v.venue_id
    AND f.venue_name = v.venue_name
    AND f.author_id = a.author_id
    AND f.full_name = a.full_name
    AND f.author_order = pa.author_order;
