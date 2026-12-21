-- Restore Oracle's guarantee: a NOT NULL text column cannot hold an empty string.
SET search_path = helpdesk;

ALTER TABLE customers       ADD CONSTRAINT customers_name_not_empty        CHECK (name <> '');
ALTER TABLE categories      ADD CONSTRAINT categories_name_not_empty       CHECK (name <> '');
ALTER TABLE agents          ADD CONSTRAINT agents_email_not_empty          CHECK (email <> '');
ALTER TABLE agents          ADD CONSTRAINT agents_full_name_not_empty      CHECK (full_name <> '');
ALTER TABLE tickets         ADD CONSTRAINT tickets_subject_not_empty       CHECK (subject <> '');
ALTER TABLE tickets         ADD CONSTRAINT tickets_status_not_empty        CHECK (status <> '');
ALTER TABLE ticket_comments ADD CONSTRAINT ticket_comments_author_not_empty CHECK (author <> '');
ALTER TABLE kb_articles     ADD CONSTRAINT kb_articles_title_not_empty     CHECK (title <> '');
ALTER TABLE kb_articles     ADD CONSTRAINT kb_articles_body_not_empty      CHECK (body <> '');
ALTER TABLE audit_log       ADD CONSTRAINT audit_log_action_not_empty      CHECK (action <> '');
