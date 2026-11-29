package app

import (
	"sync"
	"time"
)

// 实时在线传文件：服务端只转发字节帧，**不写磁盘、不写数据库、不缓冲分片**。
// 会话里只留一份元数据（谁发给谁、文件名、大小、成员列表），
// 任一方暂停 → 立刻停止转发并丢弃后续分片；双方都点继续才恢复；
// 2 分钟无活动自动清掉，所以不会占用服务器空间。
const streamTTL = 2 * time.Minute

type streamSession struct {
	mu        sync.Mutex
	sender    string
	convID    string
	name      string
	mime      string
	size      int64
	members   []string // 接收方（不含 sender）
	active    bool
	resumeSet map[string]bool
	updated   time.Time
}

type streamRegistry struct {
	mu sync.Mutex
	m  map[string]*streamSession
}

var fileStreams = &streamRegistry{m: make(map[string]*streamSession)}

func (r *streamRegistry) open(id, sender, convID, name, mime string,
	size int64, receivers []string) *streamSession {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.purgeLocked()
	ss := &streamSession{
		sender: sender, convID: convID, name: name, mime: mime, size: size,
		members: receivers, active: true,
		resumeSet: map[string]bool{}, updated: time.Now(),
	}
	r.m[id] = ss
	return ss
}

func (r *streamRegistry) get(id string) *streamSession {
	r.mu.Lock()
	defer r.mu.Unlock()
	ss := r.m[id]
	if ss == nil {
		return nil
	}
	ss.mu.Lock()
	defer ss.mu.Unlock()
	if time.Since(ss.updated) > streamTTL {
		delete(r.m, id)
		return nil
	}
	return ss
}

func (r *streamRegistry) drop(id string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	delete(r.m, id)
}

// purge 顺带在每次 open 时跑，不需要额外 goroutine
func (r *streamRegistry) purgeLocked() {
	now := time.Now()
	for k, ss := range r.m {
		ss.mu.Lock()
		stale := now.Sub(ss.updated) > streamTTL
		ss.mu.Unlock()
		if stale {
			delete(r.m, k)
		}
	}
}

func (ss *streamSession) touch() {
	ss.mu.Lock()
	ss.updated = time.Now()
	ss.mu.Unlock()
}

// pause：任一方调用都生效，立刻停止转发
func (ss *streamSession) pause(by string) {
	ss.mu.Lock()
	defer ss.mu.Unlock()
	ss.active = false
	ss.resumeSet = map[string]bool{}
	ss.updated = time.Now()
	_ = by
}

// resume：发送方 + 至少一个接收方都点了继续，才恢复
func (ss *streamSession) resume(uid string) (active bool, receivers []string) {
	ss.mu.Lock()
	defer ss.mu.Unlock()
	ss.resumeSet[uid] = true
	ss.updated = time.Now()
	hasSender := ss.resumeSet[ss.sender]
	hasReceiver := false
	for _, m := range ss.members {
		if ss.resumeSet[m] {
			hasReceiver = true
			break
		}
	}
	if hasSender && hasReceiver {
		ss.active = true
		ss.resumeSet = map[string]bool{}
	}
	return ss.active, append([]string(nil), ss.members...)
}

func (ss *streamSession) isActiveAndSender(uid string) bool {
	ss.mu.Lock()
	defer ss.mu.Unlock()
	return ss.active && ss.sender == uid
}

func (ss *streamSession) senderID() string {
	ss.mu.Lock()
	defer ss.mu.Unlock()
	return ss.sender
}

func (ss *streamSession) info() (string, string, int64, string, []string) {
	ss.mu.Lock()
	defer ss.mu.Unlock()
	return ss.name, ss.mime, ss.size, ss.convID,
		append([]string(nil), ss.members...)
}
