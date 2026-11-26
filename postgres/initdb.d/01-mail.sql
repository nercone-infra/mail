-- Creates the database of the mail server on the first start (schema/mail.sql
-- creates and updates the tables on every start).
\getenv password MAIL_DB_PASSWORD
CREATE ROLE mail LOGIN PASSWORD :'password';
CREATE DATABASE mail OWNER mail;
