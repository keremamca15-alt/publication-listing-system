USE PublicationListingSystem;

CREATE ROLE 'pls_reader';
CREATE ROLE 'pls_editor';

GRANT SELECT ON v_publications_by_author TO 'pls_reader', 'pls_editor';
GRANT SELECT ON v_publications_by_institution TO 'pls_reader', 'pls_editor';
GRANT SELECT ON v_publication_changes TO 'pls_reader', 'pls_editor';
GRANT EXECUTE ON FUNCTION fn_author_count TO 'pls_reader', 'pls_editor';

GRANT EXECUTE ON PROCEDURE sp_add_publication TO 'pls_editor';
GRANT SELECT (author_id, full_name) ON author TO 'pls_editor';
GRANT SELECT (keyword_id, keyword_text) ON keyword TO 'pls_editor';
GRANT SELECT (venue_id, venue_name) ON venue TO 'pls_editor';

GRANT SELECT (publication_id) ON publication TO 'pls_editor';
GRANT UPDATE (title, publication_year) ON publication TO 'pls_editor';

CREATE USER 'pls_reader_demo'@'localhost' IDENTIFIED BY 'ReaderDemo1!';
CREATE USER 'pls_editor_demo'@'localhost' IDENTIFIED BY 'EditorDemo1!';

GRANT 'pls_reader' TO 'pls_reader_demo'@'localhost';
GRANT 'pls_editor' TO 'pls_editor_demo'@'localhost';

SET DEFAULT ROLE 'pls_reader' TO 'pls_reader_demo'@'localhost';
SET DEFAULT ROLE 'pls_editor' TO 'pls_editor_demo'@'localhost';
