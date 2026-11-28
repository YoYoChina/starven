package app

import (
	"encoding/json"
	"sync"
)

type Hub struct {
	mu      sync.RWMutex
	clients map[string]map[*Client]struct{}
}

func NewHub() *Hub {
	return &Hub{clients: make(map[string]map[*Client]struct{})}
}

func (h *Hub) Add(c *Client) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.clients[c.userID] == nil {
		h.clients[c.userID] = make(map[*Client]struct{})
	}
	h.clients[c.userID][c] = struct{}{}
}

func (h *Hub) Remove(c *Client) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if set := h.clients[c.userID]; set != nil {
		delete(set, c)
		if len(set) == 0 {
			delete(h.clients, c.userID)
		}
	}
}

// Push 给某个用户的所有在线设备推一帧。返回是否送达。
func (h *Hub) Push(userID string, frame any) bool {
	b, err := json.Marshal(frame)
	if err != nil {
		return false
	}
	h.mu.RLock()
	set := h.clients[userID]
	targets := make([]*Client, 0, len(set))
	for c := range set {
		targets = append(targets, c)
	}
	h.mu.RUnlock()
	ok := false
	for _, c := range targets {
		select {
		case c.send <- b:
			ok = true
		default:
			// 慢客户端不阻塞，直接丢帧
		}
	}
	return ok
}

func (h *Hub) Broadcast(userIDs []string, frame any) {
	for _, id := range userIDs {
		h.Push(id, frame)
	}
}
