-- Stall plans, delivery, orders, payments, and ads for outside businesses.

-- Change a price or a limit here and it applies straight away. NULL is no limit.
CREATE TABLE plans (
    id           text PRIMARY KEY,
    rank         int NOT NULL UNIQUE,
    name         text NOT NULL,
    price_minor  bigint NOT NULL CHECK (price_minor > 0 AND price_minor % 100 = 0), -- KES a year
    max_products int CHECK (max_products > 0),
    max_delivery int NOT NULL CHECK (max_delivery > 0),
    max_promoted int NOT NULL CHECK (max_promoted >= 0),
    banner_weeks int NOT NULL CHECK (banner_weeks >= 0)
);
INSERT INTO plans VALUES
    ('starter', 1, 'Starter',  600000,   20,  2,  0, 0),
    ('growth',  2, 'Growth',  1500000,  100,  5,  3, 0),
    ('premier', 3, 'Premier', 4000000, NULL, 10, 10, 4);

CREATE TABLE ad_prices (
    placement  text PRIMARY KEY CHECK (placement IN ('hero', 'side', 'inline')),
    week_minor bigint NOT NULL CHECK (week_minor > 0 AND week_minor % 100 = 0) -- KES
);
INSERT INTO ad_prices VALUES ('hero', 300000), ('side', 150000), ('inline', 100000);

ALTER TABLE shops
    ADD plan       text REFERENCES plans,
    ADD plan_from  date,
    ADD plan_until date,                      -- last day it covers
    ADD plan_paid  bigint NOT NULL DEFAULT 0, -- for plan_from to plan_until
    ADD CHECK (num_nonnulls(plan, plan_from, plan_until) IN (0, 3));
-- Shops from before plans existed get 30 days to choose one.
UPDATE shops SET plan = 'starter', plan_from = current_date, plan_until = current_date + 30
WHERE status = 'approved';

CREATE TABLE delivery_options (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id    uuid NOT NULL REFERENCES shops ON DELETE CASCADE,
    position   int NOT NULL,
    kind       text NOT NULL CHECK (kind IN ('pickup', 'rider', 'courier')),
    name       text NOT NULL,
    details    text NOT NULL,
    fee_minor  bigint NOT NULL CHECK (fee_minor >= 0),
    free_over  bigint CHECK (free_over > 0),
    currency   text NOT NULL,
    UNIQUE (shop_id, position) DEFERRABLE INITIALLY DEFERRED
);

-- How each shop gets paid. The keys are encrypted by the API before they get here.
CREATE TABLE payment_accounts (
    shop_id     uuid NOT NULL REFERENCES shops ON DELETE CASCADE,
    method      text NOT NULL CHECK (method IN ('mpesa', 'pesapal')),
    label       text NOT NULL,
    credentials bytea NOT NULL,
    enabled     boolean NOT NULL DEFAULT true,
    PRIMARY KEY (shop_id, method)
);

CREATE TABLE orders (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    number         bigint GENERATED ALWAYS AS IDENTITY (START WITH 1001) UNIQUE,
    shop_id        uuid NOT NULL REFERENCES shops,
    name           text NOT NULL,
    phone          text NOT NULL,
    email          text NOT NULL,
    address        text NOT NULL,
    note           text NOT NULL,
    delivery_kind  text NOT NULL,
    delivery_name  text NOT NULL,
    currency       text NOT NULL,
    subtotal_minor bigint NOT NULL CHECK (subtotal_minor > 0),
    delivery_minor bigint NOT NULL CHECK (delivery_minor >= 0),
    status         text NOT NULL DEFAULT 'unpaid'
                   CHECK (status IN ('unpaid', 'paid', 'sent', 'done', 'cancelled')),
    created_at     timestamptz NOT NULL,
    paid_at        timestamptz
);
CREATE INDEX orders_shop ON orders (shop_id, created_at DESC) WHERE status <> 'unpaid';

CREATE TABLE order_items (
    order_id    uuid NOT NULL REFERENCES orders ON DELETE CASCADE,
    position    int NOT NULL,
    name        text NOT NULL,
    unit        text NOT NULL,
    price_minor bigint NOT NULL,
    quantity    int NOT NULL CHECK (quantity > 0),
    PRIMARY KEY (order_id, position)
);

-- Ads can now lead to an outside website, be booked by anyone and be paid for.
ALTER TABLE ads DROP CONSTRAINT ads_check;
ALTER TABLE ads
    ADD url         text,
    ADD owner_id    uuid REFERENCES users ON DELETE CASCADE, -- null when staff added it
    ADD status      text NOT NULL DEFAULT 'approved'
                    CHECK (status IN ('pending', 'approved', 'rejected')),
    ADD weeks       int CHECK (weeks > 0),
    ADD price_minor bigint NOT NULL DEFAULT 0 CHECK (price_minor >= 0), -- KES; 0 is included in a plan
    ADD paid_at     timestamptz,
    ADD CONSTRAINT ads_one_link CHECK (num_nonnulls(shop_id, category, url) = 1);
CREATE INDEX ads_owner ON ads (owner_id);

-- Money for an order goes to the shop. Money for a plan or an ad goes to Mezens.
CREATE TABLE payments (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id     uuid REFERENCES orders,
    ad_id        uuid REFERENCES ads ON DELETE SET NULL,
    plan_shop_id uuid REFERENCES shops,
    plan         text REFERENCES plans,
    subject      text NOT NULL,
    method       text NOT NULL CHECK (method IN ('mpesa', 'pesapal', 'manual')),
    amount_minor bigint NOT NULL CHECK (amount_minor > 0),
    currency     text NOT NULL,
    phone        text NOT NULL DEFAULT '',
    status       text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'paid', 'failed')),
    message      text NOT NULL DEFAULT '',
    secret       text NOT NULL UNIQUE, -- in the callback address, so only the provider knows it
    provider_ref text NOT NULL DEFAULT '',
    receipt      text NOT NULL DEFAULT '',
    created_at   timestamptz NOT NULL,
    checked_at   timestamptz NOT NULL,
    paid_at      timestamptz,
    CHECK (num_nonnulls(order_id, plan_shop_id) <= 1 AND (plan_shop_id IS NULL) = (plan IS NULL))
);
CREATE INDEX payments_order ON payments (order_id);
CREATE INDEX payments_ad ON payments (ad_id);
CREATE INDEX payments_plan ON payments (plan_shop_id);
CREATE INDEX payments_pending ON payments (checked_at) WHERE status = 'pending';

-- Ads already running were arranged with staff.
UPDATE ads SET paid_at = created_at;
