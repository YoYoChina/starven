CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ── 账号 ───────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS users (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    starven_id   text NOT NULL UNIQUE,
    nickname     text NOT NULL,
    avatar       text NOT NULL DEFAULT '',
    pass_hash    text NOT NULL,
    theme_color  text NOT NULL DEFAULT '#E8B25C',
    created_at   timestamptz NOT NULL DEFAULT now()
);
-- CREATE INDEX IF NOT EXISTS idx_users_nickname ON users USING gin (to_tsvector('simple', nickname));

CREATE TABLE IF NOT EXISTS starven_id_history (
    old_id          text PRIMARY KEY,
    user_id         uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    protected_until timestamptz NOT NULL
);

CREATE TABLE IF NOT EXISTS devices (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    model       text NOT NULL DEFAULT '',
    last_ip     text NOT NULL DEFAULT '',
    last_active timestamptz NOT NULL DEFAULT now(),
    revoked     boolean NOT NULL DEFAULT false
);

CREATE TABLE IF NOT EXISTS friendships (
    a          uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    b          uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    state      text NOT NULL DEFAULT 'pending',
    circle_id  uuid,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (a, b)
);

CREATE TABLE IF NOT EXISTS circles (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name         text NOT NULL,
    invite_code  text NOT NULL UNIQUE,
    member_count int NOT NULL DEFAULT 0,
    created_at   timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT circles_max_8 CHECK (member_count <= 8)
);

CREATE TABLE IF NOT EXISTS circle_members (
    circle_id uuid NOT NULL REFERENCES circles(id) ON DELETE CASCADE,
    user_id   uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    PRIMARY KEY (circle_id, user_id)
);

-- ── 会话 ───────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS conversations (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    type       text NOT NULL DEFAULT 'group',
    title      text NOT NULL,
    last_seq   bigint NOT NULL DEFAULT 0,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS conv_members (
    conv_id uuid NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    PRIMARY KEY (conv_id, user_id)
);

CREATE TABLE IF NOT EXISTS messages (
    id         bigserial PRIMARY KEY,
    conv_id    uuid NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    seq        bigint NOT NULL,
    sender     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    type       text NOT NULL DEFAULT 'text',
    payload    jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (conv_id, seq)
);
CREATE INDEX IF NOT EXISTS idx_messages_conv_seq ON messages (conv_id, seq);

-- ── 今日一问 / 被回应 ───────────────────────────────────
CREATE TABLE IF NOT EXISTS questions (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    q_date      date NOT NULL UNIQUE,
    type        text NOT NULL DEFAULT 'binary',
    title       text NOT NULL,
    opt_a       text NOT NULL,
    opt_b       text NOT NULL,
    is_official boolean NOT NULL DEFAULT true,
    created_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS answers (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    q_id       uuid NOT NULL REFERENCES questions(id) ON DELETE CASCADE,
    user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    choice     text NOT NULL CHECK (choice IN ('A', 'B')),
    remark     text NOT NULL DEFAULT '',
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (q_id, user_id)
);
CREATE INDEX IF NOT EXISTS idx_answers_q_choice ON answers (q_id, choice);

CREATE TABLE IF NOT EXISTS notify_rules (
    user_id     uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    same_enabled boolean NOT NULL DEFAULT true,
    reply_enabled boolean NOT NULL DEFAULT true,
    same_cap    int NOT NULL DEFAULT 2,
    reply_cap   int NOT NULL DEFAULT 5,
    quiet_start int NOT NULL DEFAULT 23,
    quiet_end   int NOT NULL DEFAULT 8
);

CREATE TABLE IF NOT EXISTS notify_log (
    id         bigserial PRIMARY KEY,
    user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    category   text NOT NULL,
    ref_key    text NOT NULL,
    text       text NOT NULL,
    pushed     boolean NOT NULL DEFAULT false,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_notify_user_cat ON notify_log (user_id, category, created_at);
-- CREATE UNIQUE INDEX IF NOT EXISTS idx_notify_dedup ON notify_log (user_id, ref_key, (created_at::date));

-- ── 文件元数据（服务端不存字节） ─────────────────────────
CREATE TABLE IF NOT EXISTS file_meta (
    file_id     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    sha256      text NOT NULL,
    size_bytes  bigint NOT NULL,
    mime        text NOT NULL DEFAULT '',
    owner       uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    conv_id     uuid,
    object_key  text NOT NULL,
    ref_count   int NOT NULL DEFAULT 1,
    expires_at  timestamptz,
    created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_file_dedup ON file_meta (sha256, size_bytes);

-- ── 占位表（P1/P2 使用） ────────────────────────────────
CREATE TABLE IF NOT EXISTS posts (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    author     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    body       text NOT NULL,
    topic      text NOT NULL DEFAULT '',
    visibility text NOT NULL DEFAULT 'public',
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS repos (
    id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    owner               uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    name                text NOT NULL,
    max_single_file_mb  int NOT NULL DEFAULT 25,
    default_branch      text NOT NULL DEFAULT 'main',
    created_at          timestamptz NOT NULL DEFAULT now(),
    UNIQUE (owner, name)
);

CREATE TABLE IF NOT EXISTS activities (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    config_json    jsonb NOT NULL DEFAULT '{}'::jsonb,
    halo_post_ref  text NOT NULL DEFAULT '',
    state          text NOT NULL DEFAULT 'draft',
    created_at     timestamptz NOT NULL DEFAULT now()
);

-- ── P1：账号外观 / 流星号 30 天冷却 / 积分会员 / 动态 ─────────
ALTER TABLE users ADD COLUMN IF NOT EXISTS starven_id_changed_at timestamptz;
ALTER TABLE users ADD COLUMN IF NOT EXISTS avatar_emoji text NOT NULL DEFAULT '';
ALTER TABLE users ADD COLUMN IF NOT EXISTS avatar_frame text NOT NULL DEFAULT '';
ALTER TABLE posts ADD COLUMN IF NOT EXISTS seed_key text;
CREATE UNIQUE INDEX IF NOT EXISTS idx_posts_seed_key ON posts (seed_key) WHERE seed_key IS NOT NULL;

CREATE TABLE IF NOT EXISTS user_points (
    user_id     uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    balance     int NOT NULL DEFAULT 0,
    updated_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS point_logs (
    id          bigserial PRIMARY KEY,
    user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    delta       int NOT NULL,
    reason      text NOT NULL,
    created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_point_logs_user ON point_logs (user_id, created_at);

CREATE TABLE IF NOT EXISTS signin_logs (
    user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    day        date NOT NULL,
    gained     int NOT NULL DEFAULT 10,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, day)
);

CREATE TABLE IF NOT EXISTS memberships (
    user_id     uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    tier        text NOT NULL DEFAULT 'free',
    expires_at  timestamptz,
    updated_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS post_reactions (
    post_id    uuid NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (post_id, user_id)
);

CREATE TABLE IF NOT EXISTS official_topics (
    id          int PRIMARY KEY DEFAULT 1,
    title       text NOT NULL,
    subtitle    text NOT NULL,
    updated_at  timestamptz NOT NULL DEFAULT now()
);

-- ── P2：会话能力（私聊/群聊/已读/撤回/引用/通话房间）────────
ALTER TABLE conversations ADD COLUMN IF NOT EXISTS is_group boolean NOT NULL DEFAULT true;
ALTER TABLE conversations ADD COLUMN IF NOT EXISTS owner uuid;
ALTER TABLE conv_members ADD COLUMN IF NOT EXISTS member_nick text NOT NULL DEFAULT '';
ALTER TABLE messages ADD COLUMN IF NOT EXISTS recalled boolean NOT NULL DEFAULT false;
ALTER TABLE messages ADD COLUMN IF NOT EXISTS reply_to bigint;
ALTER TABLE messages ADD COLUMN IF NOT EXISTS file_id text NOT NULL DEFAULT '';

CREATE TABLE IF NOT EXISTS message_reads (
    conv_id    uuid NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    seq        bigint NOT NULL,
    user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (conv_id, seq, user_id)
);
CREATE INDEX IF NOT EXISTS idx_msg_reads_user ON message_reads (user_id, conv_id);

CREATE TABLE IF NOT EXISTS call_rooms (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    conv_id     uuid NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    kind        text NOT NULL DEFAULT 'voice',
    state       text NOT NULL DEFAULT 'active',
    created_by  uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS call_members (
    room_id    uuid NOT NULL REFERENCES call_rooms(id) ON DELETE CASCADE,
    user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    muted      boolean NOT NULL DEFAULT false,
    joined_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (room_id, user_id)
);

-- ── P3：积分任务 / 会员记录 / 徽章 / 话题共创 ───────────────
-- 每日任务去重：同一天同一类行为最多给几次分，防刷
CREATE TABLE IF NOT EXISTS point_tasks (
    user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    day        date NOT NULL,
    task       text NOT NULL,
    times      int NOT NULL DEFAULT 0,
    PRIMARY KEY (user_id, day, task)
);

CREATE TABLE IF NOT EXISTS member_history (
    id          bigserial PRIMARY KEY,
    user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    tier        text NOT NULL,
    cost        int NOT NULL,
    expires_at  timestamptz NOT NULL,
    created_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS topic_votes (
    user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    option_id  text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id)
);

CREATE TABLE IF NOT EXISTS topic_options (
    id      text PRIMARY KEY,
    title   text NOT NULL,
    active  boolean NOT NULL DEFAULT true
);

CREATE TABLE IF NOT EXISTS topic_nominations (
    id          bigserial PRIMARY KEY,
    user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    title       text NOT NULL,
    created_at  timestamptz NOT NULL DEFAULT now()
);


-- ── P5：全量收口新增表 ───────────────────────────────────
CREATE TABLE IF NOT EXISTS center_claims (
    user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    day     date NOT NULL,
    task    text NOT NULL,
    claimed_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, day, task)
);

CREATE TABLE IF NOT EXISTS post_media (
    id      bigserial PRIMARY KEY,
    post_id uuid NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    url     text NOT NULL
);

CREATE TABLE IF NOT EXISTS post_comments (
    id         bigserial PRIMARY KEY,
    post_id    uuid NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    body       text NOT NULL,
    deleted    boolean NOT NULL DEFAULT false,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_post_comments_post ON post_comments (post_id, created_at);

CREATE TABLE IF NOT EXISTS post_likes (
    post_id    uuid NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (post_id, user_id)
);

CREATE TABLE IF NOT EXISTS saved_posts (
    post_id    uuid NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (post_id, user_id)
);

CREATE TABLE IF NOT EXISTS icebreak_posts (
    id         bigserial PRIMARY KEY,
    user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    body       text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS icebreak_questions (
    id         bigserial PRIMARY KEY,
    target_id  bigint NOT NULL REFERENCES icebreak_posts(id) ON DELETE CASCADE,
    asker      uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    body       text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS companions (
    id         bigserial PRIMARY KEY,
    user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    goal       text NOT NULL,
    when_at    text NOT NULL DEFAULT '',
    note       text NOT NULL DEFAULT '',
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS companion_joins (
    companion_id bigint NOT NULL REFERENCES companions(id) ON DELETE CASCADE,
    user_id      uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at   timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (companion_id, user_id)
);

CREATE TABLE IF NOT EXISTS voice_rooms (
    id         bigserial PRIMARY KEY,
    owner      uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    title      text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS voice_seats (
    room_id   bigint NOT NULL REFERENCES voice_rooms(id) ON DELETE CASCADE,
    user_id   uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    role      text NOT NULL DEFAULT 'listener',
    joined_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (room_id, user_id)
);

CREATE TABLE IF NOT EXISTS buddy_intents (
    id         bigserial PRIMARY KEY,
    user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    intent     text NOT NULL,
    note       text NOT NULL DEFAULT '',
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS location_shares (
    user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    conv_id    uuid NOT NULL,
    lat        double precision NOT NULL,
    lng        double precision NOT NULL,
    source     text NOT NULL DEFAULT 'GNSS / 北斗优先',
    expires_at timestamptz NOT NULL,
    PRIMARY KEY (user_id, conv_id)
);

CREATE TABLE IF NOT EXISTS community_posts (
    id         bigserial PRIMARY KEY,
    user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    body       text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS tracks (
    id         int PRIMARY KEY,
    title      text NOT NULL,
    artist     text NOT NULL,
    cover      text NOT NULL DEFAULT '',
    url        text NOT NULL,
    duration   int NOT NULL DEFAULT 0,
    source     text NOT NULL DEFAULT '自建源',
    sort_order int NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS open_repos (
    name        text PRIMARY KEY,
    description text NOT NULL,
    language    text NOT NULL,
    stars       int NOT NULL DEFAULT 0,
    url         text NOT NULL,
    license     text NOT NULL DEFAULT 'MIT'
);

CREATE TABLE IF NOT EXISTS question_bank (
    id       text PRIMARY KEY,
    title    text NOT NULL,
    opt_a    text NOT NULL,
    opt_b    text NOT NULL,
    category text NOT NULL DEFAULT '日常'
);
