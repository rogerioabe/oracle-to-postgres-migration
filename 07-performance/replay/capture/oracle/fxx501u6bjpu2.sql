SELECT article_id, title FROM helpdesk.kb_articles WHERE UPPER(title) LIKE UPPER(:1);
