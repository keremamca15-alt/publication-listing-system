-- Existing installations only. Fresh installs already include this grant in 05_roles.sql.
USE PublicationListingSystem;
GRANT SELECT (venue_id, venue_name) ON venue TO 'pls_editor';
