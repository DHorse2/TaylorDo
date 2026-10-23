-- File: Create_WebResourceTables.sql
-- MySQL 8 schema for prospecting and research websites, forums, page captures,
-- extracted links, and unreviewed contact points.

CREATE TABLE IF NOT EXISTS web_resources (
    id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    resource_type VARCHAR(32) NOT NULL,
    name VARCHAR(255) NOT NULL,
    canonical_url VARCHAR(2048) NOT NULL,
    canonical_url_sha256 CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    domain_name VARCHAR(255) NOT NULL,
    description TEXT,
    prospecting_status VARCHAR(32) NOT NULL DEFAULT 'unreviewed',
    notes LONGTEXT,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    updated_at TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6)
        ON UPDATE CURRENT_TIMESTAMP(6),
    deleted_at TIMESTAMP(6) NULL DEFAULT NULL,

    CONSTRAINT check_web_resources_type
        CHECK (resource_type IN ('forum', 'website')),
    CONSTRAINT check_web_resources_prospecting_status
        CHECK (prospecting_status IN (
            'unreviewed', 'candidate', 'contacted', 'qualified', 'rejected'
        )),
    UNIQUE KEY uq_web_resources_canonical_url_sha256 (canonical_url_sha256),
    KEY idx_web_resources_type (resource_type),
    KEY idx_web_resources_domain (domain_name),
    KEY idx_web_resources_prospecting_status (prospecting_status),
    KEY idx_web_resources_active (is_active, deleted_at)
);

CREATE TABLE IF NOT EXISTS web_resource_discoveries (
    id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    web_resource_id BIGINT UNSIGNED NOT NULL,
    source_url VARCHAR(2048) NOT NULL,
    source_url_sha256 CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    source_title VARCHAR(255),
    source_rank SMALLINT UNSIGNED,
    source_external_id VARCHAR(255),
    discovered_at TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),

    CONSTRAINT fk_web_resource_discoveries_resource
        FOREIGN KEY (web_resource_id) REFERENCES web_resources(id)
        ON DELETE CASCADE,
    UNIQUE KEY uq_web_resource_discoveries_resource_source (
        web_resource_id,
        source_url_sha256
    ),
    KEY idx_web_resource_discoveries_source (source_url_sha256),
    KEY idx_web_resource_discoveries_rank (source_rank)
);

CREATE TABLE IF NOT EXISTS web_resource_pages (
    id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    web_resource_id BIGINT UNSIGNED NOT NULL,
    page_url VARCHAR(2048) NOT NULL,
    page_url_sha256 CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    final_url VARCHAR(2048),
    capture_key_sha256 CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    archive_path VARCHAR(1024),
    archive_path_sha256 CHAR(64) CHARACTER SET ascii COLLATE ascii_bin,
    fetch_status VARCHAR(20) NOT NULL,
    http_status SMALLINT UNSIGNED,
    content_type VARCHAR(255),
    content_bytes BIGINT UNSIGNED,
    content_sha256 CHAR(64) CHARACTER SET ascii COLLATE ascii_bin,
    downloaded_at TIMESTAMP(6) NULL,
    fetch_error TEXT,
    created_at TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),

    CONSTRAINT fk_web_resource_pages_resource
        FOREIGN KEY (web_resource_id) REFERENCES web_resources(id)
        ON DELETE CASCADE,
    CONSTRAINT check_web_resource_pages_fetch_status
        CHECK (fetch_status IN ('downloaded', 'failed', 'not_requested')),
    UNIQUE KEY uq_web_resource_pages_capture_key (capture_key_sha256),
    KEY idx_web_resource_pages_resource (web_resource_id),
    KEY idx_web_resource_pages_page_url (page_url_sha256),
    KEY idx_web_resource_pages_http_status (http_status),
    KEY idx_web_resource_pages_downloaded_at (downloaded_at)
);

CREATE TABLE IF NOT EXISTS web_resource_extracted_links (
    id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    web_resource_page_id BIGINT UNSIGNED NOT NULL,
    target_url VARCHAR(2048) NOT NULL,
    target_url_sha256 CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    link_text VARCHAR(1000),
    link_kind VARCHAR(32) NOT NULL DEFAULT 'page',
    is_same_domain BOOLEAN NOT NULL DEFAULT FALSE,
    rel_value VARCHAR(255),
    source_element VARCHAR(32),
    source_class VARCHAR(255),
    source_context VARCHAR(1000),
    created_at TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),

    CONSTRAINT fk_web_resource_extracted_links_page
        FOREIGN KEY (web_resource_page_id) REFERENCES web_resource_pages(id)
        ON DELETE CASCADE,
    CONSTRAINT check_web_resource_extracted_links_kind
        CHECK (link_kind IN ('page', 'email', 'phone', 'social', 'feed', 'other')),
    UNIQUE KEY uq_web_resource_extracted_links_page_target (
        web_resource_page_id,
        target_url_sha256
    ),
    KEY idx_web_resource_extracted_links_target (target_url_sha256),
    KEY idx_web_resource_extracted_links_kind (link_kind)
);

CREATE TABLE IF NOT EXISTS web_resource_contact_points (
    id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    web_resource_page_id BIGINT UNSIGNED NOT NULL,
    contact_type VARCHAR(32) NOT NULL,
    contact_value VARCHAR(1000) NOT NULL,
    contact_value_sha256 CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    source_context VARCHAR(1000),
    review_status VARCHAR(32) NOT NULL DEFAULT 'unreviewed',
    created_at TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    reviewed_at TIMESTAMP(6) NULL,

    CONSTRAINT fk_web_resource_contact_points_page
        FOREIGN KEY (web_resource_page_id) REFERENCES web_resource_pages(id)
        ON DELETE CASCADE,
    CONSTRAINT check_web_resource_contact_points_type
        CHECK (contact_type IN ('email', 'phone', 'social')),
    CONSTRAINT check_web_resource_contact_points_review_status
        CHECK (review_status IN ('unreviewed', 'accepted', 'rejected')),
    UNIQUE KEY uq_web_resource_contact_points_page_value (
        web_resource_page_id,
        contact_type,
        contact_value_sha256
    ),
    KEY idx_web_resource_contact_points_type (contact_type),
    KEY idx_web_resource_contact_points_review (review_status)
);

CREATE TABLE IF NOT EXISTS web_resource_tags (
    web_resource_id BIGINT UNSIGNED NOT NULL,
    tag_name VARCHAR(100) NOT NULL,
    created_at TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),

    PRIMARY KEY (web_resource_id, tag_name),
    CONSTRAINT fk_web_resource_tags_resource
        FOREIGN KEY (web_resource_id) REFERENCES web_resources(id)
        ON DELETE CASCADE,
    KEY idx_web_resource_tags_name (tag_name)
);

CREATE TABLE IF NOT EXISTS contact_web_resources (
    contact_id INT NOT NULL,
    web_resource_id BIGINT UNSIGNED NOT NULL,
    relationship_type VARCHAR(50) NOT NULL DEFAULT 'research',
    notes TEXT,
    created_at TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    updated_at TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6)
        ON UPDATE CURRENT_TIMESTAMP(6),

    PRIMARY KEY (contact_id, web_resource_id, relationship_type),
    CONSTRAINT fk_contact_web_resources_contact
        FOREIGN KEY (contact_id) REFERENCES contacts(id)
        ON DELETE CASCADE,
    CONSTRAINT fk_contact_web_resources_resource
        FOREIGN KEY (web_resource_id) REFERENCES web_resources(id)
        ON DELETE CASCADE,
    KEY idx_contact_web_resources_resource (web_resource_id),
    KEY idx_contact_web_resources_relationship (relationship_type)
);
