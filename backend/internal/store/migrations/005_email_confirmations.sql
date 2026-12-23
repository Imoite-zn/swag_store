-- When the person showed that they can read email sent to their address.
ALTER TABLE users ADD email_confirmed_at timestamptz;

-- Links that confirm an address. They keep working until they expire, so that
-- opening one twice does no harm.
CREATE TABLE email_confirmations (
    token_hash bytea PRIMARY KEY,
    user_id    uuid NOT NULL REFERENCES users ON DELETE CASCADE,
    email      text NOT NULL,
    expires_at timestamptz NOT NULL
);
CREATE INDEX email_confirmations_user ON email_confirmations (user_id);
