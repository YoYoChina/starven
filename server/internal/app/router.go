package app

import (
	"net/http"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/go-chi/chi/v5/middleware"
)

func (s *Server) Routes() http.Handler {
	r := chi.NewRouter()
	r.Use(middleware.RequestID)
	r.Use(middleware.RealIP)
	r.Use(middleware.Recoverer)
	// 不要在这里加 Timeout：它会给 /ws 的连接也套上 deadline，长连接会被掐断

	r.Get("/api/health", func(w http.ResponseWriter, _ *http.Request) {
		writeJSON(w, 200, map[string]any{
			"ok": true, "service": "starven", "started": s.Started.Format(time.RFC3339),
		})
	})

	r.Route("/api", func(r chi.Router) {
		// 公开
		r.Post("/auth/register", s.handleRegister)
		r.Post("/auth/login", s.handleLogin)
		r.Post("/auth/refresh", s.handleRefresh)

		// 需要登录
		r.Group(func(r chi.Router) {
			r.Use(s.auth)

			r.HandleFunc("/me", s.handleMe)
			r.HandleFunc("/me/notify", s.handleNotifyRule)
			r.Get("/users/search", s.handleUserSearch)

			// P1：积分会员 / 每日签到 / 流星号 30 天一改 / 动态内容池
			r.Get("/me/points", s.handlePoints)
			r.Post("/me/checkin", s.handleCheckin)
			r.Post("/me/member/redeem", s.handleRedeem)
			r.Patch("/me/starven-id", s.handleChangeStarvenID)
			r.Get("/feed", s.handleFeed)
			r.Post("/feed/same", s.handleFeedSame)

			// P3：积分任务 / 连签 / 徽章 / 会员记录 / 轻度共创
			r.Get("/me/points/logs", s.handlePointLogs)
			r.Get("/me/streak", s.handleStreak)
			r.Get("/me/badges", s.handleBadges)
			r.Get("/me/member/history", s.handleMemberHistory)
			r.Get("/topics/poll", s.handleTopicPoll)
			r.Post("/topics/vote", s.handleTopicVote)
			r.Post("/topics/nominate", s.handleTopicNominate)

			r.Get("/conversations", s.handleConversations)
			r.Get("/conversations/{id}/messages", s.handleHistory)

			// P2：私聊/群聊、已读、撤回、引用、破冰卡、通话房间
			r.Post("/conversations", s.handleCreateConversation)
			r.Post("/conversations/{id}/members", s.handleAddMembers)
			r.Patch("/conversations/{id}/nick", s.handleMemberNick)
			r.Post("/conversations/{id}/read", s.handleMarkRead)
			r.Post("/messages/recall", s.handleRecall)
			r.Get("/icebreakers", s.handleIcebreakers)
			r.Post("/calls", s.handleCreateCall)
			r.Get("/calls/{id}", s.handleCallState)
			r.Post("/calls/{id}/join", s.handleCallJoin)
			r.Post("/calls/{id}/leave", s.handleCallLeave)
			r.Post("/calls/{id}/mute", s.handleCallMute)

			r.Get("/pulse/today", s.handleToday)
			r.Get("/pulse/answers", s.handleAnswers)
			r.Post("/pulse/answer", s.handleAnswer)
			r.Post("/pulse/cheer", s.handleCheer)

			r.Get("/files/quota", s.handleQuota)
			r.Post("/files/ticket", s.handleTicket)
			r.Post("/files/complete", s.handleComplete)
			r.Get("/files/{id}", s.handleFileGet)

			// ── P1/P2 占位：明确返回 501，避免误以为已实现 ──
			placeholders := map[string]string{
				"/community":  "社区",
				"/repos":      "开源仓库",
				"/rtc":        "语音通话",
				"/activities": "拍摄项目插件",
				"/circles":    "小圈子",
				"/friends":    "好友关系",
				"/ai":         "AI 接入代理",
			}
			for prefix, name := range placeholders {
				p, n := prefix, name
				r.HandleFunc(p+"/*", func(w http.ResponseWriter, _ *http.Request) {
					writeJSON(w, 501, Placeholder(n))
				})
				r.HandleFunc(p, func(w http.ResponseWriter, _ *http.Request) {
					writeJSON(w, 501, Placeholder(n))
				})
			}
		})
	})

	r.Get("/ws", s.handleWS)

	return cors(s.Cfg.AllowOrigin, r)
}
