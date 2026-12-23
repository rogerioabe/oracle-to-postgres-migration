-- Schema owner: holds the objects, nobody logs in as it
CREATE USER helpdesk NO AUTHENTICATION
  DEFAULT TABLESPACE users
  QUOTA UNLIMITED ON users;
