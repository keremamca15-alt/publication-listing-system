-- Upgrade an existing Phase 3/4 database in MySQL Workbench.
-- Run this file alone with the account that installed the schema and roles.
-- Existing publications and author links are preserved.
USE PublicationListingSystem;

DROP PROCEDURE IF EXISTS sp_add_publication;
DELIMITER //
CREATE PROCEDURE sp_add_publication(
    IN p_title VARCHAR(255), IN p_year SMALLINT, IN p_venue_id INT,
    IN p_type VARCHAR(20), IN p_author_ids LONGTEXT, OUT p_publication_id INT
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
    -- The form sends an ordered JSON array. Accept a single Phase 3 ID as well.
    IF p_author_ids IS NULL OR JSON_VALID(p_author_ids) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid author list';
    END IF;
    IF JSON_TYPE(p_author_ids) = 'INTEGER' THEN
        SET p_author_ids = JSON_ARRAY(CAST(p_author_ids AS SIGNED));
    END IF;
    IF JSON_TYPE(p_author_ids) <> 'ARRAY' OR JSON_LENGTH(p_author_ids) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Choose at least one author';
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
    COMMIT;
END//
DELIMITER ;

GRANT EXECUTE ON PROCEDURE sp_add_publication TO 'pls_editor';
-- An editor can also select authors who have no publications yet.
GRANT SELECT (author_id, full_name) ON author TO 'pls_editor';

-- A successful upgrade shows p_author_ids as the fifth parameter.
SHOW CREATE PROCEDURE sp_add_publication;
