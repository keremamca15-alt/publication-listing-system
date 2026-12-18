USE PublicationListingSystem;

CREATE TABLE publication_edit_log (
    edit_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    publication_id INT NOT NULL,
    changed_at TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    changed_by VARCHAR(288) NOT NULL,
    old_title VARCHAR(255) NOT NULL,
    new_title VARCHAR(255) NOT NULL,
    old_year SMALLINT NOT NULL,
    new_year SMALLINT NOT NULL,
    old_venue_id INT NOT NULL,
    new_venue_id INT NOT NULL
) ENGINE = InnoDB;

CREATE VIEW v_publications_by_author AS
SELECT a.author_id, a.full_name, pa.author_order, p.publication_id, p.title, p.publication_year
FROM author AS a
JOIN publication_author AS pa ON pa.author_id = a.author_id
JOIN publication AS p ON p.publication_id = pa.publication_id;

CREATE VIEW v_publications_by_institution AS
SELECT DISTINCT i.institution_id, i.institution_name, p.publication_id, p.title, p.publication_year
FROM institution AS i
JOIN author AS a ON a.institution_id = i.institution_id
JOIN publication_author AS pa ON pa.author_id = a.author_id
JOIN publication AS p ON p.publication_id = pa.publication_id;

-- Keeps the editor account and recorded field values private.
CREATE VIEW v_publication_changes AS
SELECT edit_id, publication_id, changed_at FROM publication_edit_log;

DELIMITER //
CREATE FUNCTION fn_author_count(p_publication_id INT)
RETURNS INT
NOT DETERMINISTIC READS SQL DATA
BEGIN
    RETURN (SELECT COUNT(*) FROM publication_author WHERE publication_id = p_publication_id);
END//

CREATE PROCEDURE sp_add_publication(
    IN p_title VARCHAR(255), IN p_year SMALLINT, IN p_venue_id INT,
    IN p_type VARCHAR(20), IN p_author_ids LONGTEXT,
    IN p_keyword_ids LONGTEXT, OUT p_publication_id INT
)
MODIFIES SQL DATA
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_publication_id = NULL;
        RESIGNAL;
    END;
    START TRANSACTION;
    IF p_title IS NULL OR TRIM(p_title) = '' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A title is required';
    END IF;
    IF p_author_ids IS NULL OR JSON_VALID(p_author_ids) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid author list';
    END IF;
    IF JSON_TYPE(p_author_ids) = 'INTEGER' THEN
        SET p_author_ids = JSON_ARRAY(CAST(p_author_ids AS SIGNED));
    END IF;
    IF JSON_TYPE(p_author_ids) <> 'ARRAY' OR JSON_LENGTH(p_author_ids) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Choose at least one author';
    END IF;
    IF p_keyword_ids IS NULL OR JSON_VALID(p_keyword_ids) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid keyword list';
    END IF;
    IF JSON_SCHEMA_VALID(
        '{"type":"array","items":{"type":"integer","minimum":1,"maximum":2147483647}}',
        p_keyword_ids
    ) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Expected an array of positive keyword IDs';
    END IF;
    INSERT INTO publication (title, publication_year, venue_id)
    VALUES (TRIM(p_title), p_year, p_venue_id);
    SET p_publication_id = LAST_INSERT_ID();
    IF p_type = 'book' THEN
        INSERT INTO book (publication_id) VALUES (p_publication_id);
    ELSEIF p_type = 'journal_article' THEN
        INSERT INTO journal_article (publication_id) VALUES (p_publication_id);
    ELSE
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Choose book or journal_article';
    END IF;
    -- FOR ORDINALITY numbers the array elements starting at 1.
    INSERT INTO publication_author (publication_id, author_id, author_order)
    SELECT p_publication_id, authors.author_id, authors.author_order
    FROM JSON_TABLE(p_author_ids, '$[*]' COLUMNS (
        author_order FOR ORDINALITY,
        author_id INT PATH '$' ERROR ON EMPTY ERROR ON ERROR
    )) AS authors;
    INSERT INTO publication_keyword (publication_id, keyword_id)
    SELECT p_publication_id, k.keyword_id
    FROM JSON_TABLE(p_keyword_ids, '$[*]' COLUMNS (
        keyword_id INT PATH '$' ERROR ON EMPTY ERROR ON ERROR
    )) AS k;
    COMMIT;
END//

CREATE TRIGGER trg_audit_publication_update
AFTER UPDATE ON publication FOR EACH ROW
BEGIN
    IF BINARY OLD.title <> BINARY NEW.title OR OLD.publication_year <> NEW.publication_year
       OR OLD.venue_id <> NEW.venue_id THEN
        INSERT INTO publication_edit_log
            (publication_id, changed_by, old_title, new_title, old_year, new_year, old_venue_id, new_venue_id)
        VALUES (NEW.publication_id, USER(), OLD.title, NEW.title, OLD.publication_year,
                NEW.publication_year, OLD.venue_id, NEW.venue_id);
    END IF;
END//

-- Rejects an article insert if the publication is already registered as a book.
CREATE TRIGGER trg_check_article_subtype
BEFORE INSERT ON journal_article FOR EACH ROW
BEGIN
    IF EXISTS (SELECT 1 FROM book WHERE publication_id = NEW.publication_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This publication is already a book';
    END IF;
END//
DELIMITER ;
