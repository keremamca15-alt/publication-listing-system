USE PublicationListingSystem;

CREATE VIEW v_publications_by_keyword AS
SELECT k.keyword_text, p.publication_id, p.title, p.publication_year
FROM keyword AS k
JOIN publication_keyword AS pk ON pk.keyword_id = k.keyword_id
JOIN publication AS p ON p.publication_id = pk.publication_id;

DELIMITER //
CREATE PROCEDURE sp_delete_publication(IN p_id INT)
BEGIN
    DECLARE existing_id INT DEFAULT NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;
    START TRANSACTION;
    SELECT publication_id INTO existing_id FROM publication
    WHERE publication_id = p_id FOR UPDATE;
    IF existing_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Publication does not exist';
    END IF;
    DELETE FROM publication_link WHERE publication_id = p_id;
    DELETE FROM publication_keyword WHERE publication_id = p_id;
    DELETE FROM publication_author WHERE publication_id = p_id;
    DELETE FROM book WHERE publication_id = p_id;
    DELETE FROM journal_article WHERE publication_id = p_id;
    DELETE FROM publication WHERE publication_id = p_id;
    COMMIT;
END//
DELIMITER ;

GRANT SELECT ON v_publications_by_keyword TO 'pls_reader','pls_editor';
GRANT EXECUTE ON PROCEDURE sp_delete_publication TO 'pls_editor';
