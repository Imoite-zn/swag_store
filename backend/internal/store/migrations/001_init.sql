CREATE TABLE users (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    email         text NOT NULL UNIQUE CHECK (email = lower(email)),
    password_hash text NOT NULL,
    is_staff      boolean NOT NULL DEFAULT false,
    created_at    timestamptz NOT NULL DEFAULT now()
);

-- Only a hash of each token is stored, so a leaked table can't be replayed.
CREATE TABLE sessions (
    token_hash bytea PRIMARY KEY,
    user_id    uuid NOT NULL REFERENCES users ON DELETE CASCADE,
    expires_at timestamptz NOT NULL
);
CREATE INDEX sessions_user ON sessions (user_id);

CREATE TABLE shops (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    owner_id      uuid UNIQUE REFERENCES users ON DELETE CASCADE, -- null for demo shops
    name          text NOT NULL,
    tagline       text NOT NULL,
    location      text NOT NULL,
    contact_email text NOT NULL,
    color         text NOT NULL,
    currency      text NOT NULL DEFAULT 'KES',
    cert_body     text NOT NULL,
    cert_number   text NOT NULL,
    cert_expires  date NOT NULL,
    status        text NOT NULL DEFAULT 'pending'
                  CHECK (status IN ('pending', 'approved', 'rejected')),
    reviewed_by   uuid REFERENCES users ON DELETE SET NULL,
    reviewed_at   timestamptz,
    created_at    timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE UNIQUE INDEX shops_name ON shops (lower(name));

-- Prices are whole numbers of the currency's smallest unit (cents for KES).
CREATE TABLE products (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id         uuid NOT NULL REFERENCES shops ON DELETE CASCADE,
    name            text NOT NULL,
    description     text NOT NULL,
    ingredients     text NOT NULL,
    category        text NOT NULL,
    price_minor     bigint NOT NULL CHECK (price_minor > 0),
    old_price_minor bigint CHECK (old_price_minor > price_minor),
    currency        text NOT NULL,
    unit            text NOT NULL,
    art             text NOT NULL,
    color           text NOT NULL,
    diets           text[] NOT NULL DEFAULT '{}',
    sponsored       boolean NOT NULL DEFAULT false,
    status          text NOT NULL DEFAULT 'pending'
                    CHECK (status IN ('pending', 'approved', 'rejected')),
    reviewed_by     uuid REFERENCES users ON DELETE SET NULL,
    reviewed_at     timestamptz,
    created_at      timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX products_shop ON products (shop_id);
CREATE INDEX products_pending ON products (created_at) WHERE status = 'pending';

CREATE TABLE ads (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    placement  text NOT NULL CHECK (placement IN ('hero', 'side', 'inline')),
    advertiser text NOT NULL,
    headline   text NOT NULL,
    body       text NOT NULL,
    cta        text NOT NULL,
    background text NOT NULL,
    art        jsonb NOT NULL DEFAULT '[]',
    shop_id    uuid REFERENCES shops ON DELETE CASCADE,
    category   text,
    starts_at  timestamptz,
    ends_at    timestamptz,
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    CHECK (num_nonnulls(shop_id, category) = 1),
    CHECK (ends_at > starts_at)
);
