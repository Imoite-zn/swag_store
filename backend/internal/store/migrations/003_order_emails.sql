-- Emails telling shops about orders that have been paid for. A row is added
-- together with the payment, so none is lost if the mail server is down.

CREATE TABLE order_emails (
    order_id   uuid PRIMARY KEY REFERENCES orders ON DELETE CASCADE,
    created_at timestamptz NOT NULL,
    next_try   timestamptz NOT NULL,
    attempts   int NOT NULL DEFAULT 0,
    sent_at    timestamptz
);
CREATE INDEX order_emails_waiting ON order_emails (next_try) WHERE sent_at IS NULL;
