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
			r.HandleFunc("/me/avatar", s.handleMeAvatar)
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
			// 第 7 批：真实音频媒体层（LiveKit AccessToken）
			r.Post("/rtc/token", s.handleCallToken)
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

			// ── P5：积分中心（点进去领积分）─────────────────────
			r.Get("/points/center", s.handlePointsCenter)
			r.Post("/points/claim", s.handlePointsClaim)
			r.Post("/points/ping", s.handleTaskPing)

			// ── P5：QQ 动态形式 ────────────────────────────────
			r.Post("/feed/post", s.handleFeedPost)
			r.HandleFunc("/feed/comments", s.handleFeedComments)
			r.Post("/feed/like", s.handleFeedLike)
			r.Post("/feed/save", s.handleFeedSave)
			r.Get("/me/collections", s.handleCollections)
			r.Get("/me/recap", s.handleRecap)

			// ── P5：关系沉淀 ──────────────────────────────────
			r.HandleFunc("/icebreak", s.handleIcebreak)
			r.Get("/relations/{peer}", s.handleRelation)
			r.HandleFunc("/circles", s.handleCircles)
			r.Post("/circles/{id}/join", s.handleCircleJoin)
			r.HandleFunc("/companions", s.handleCompanions)
			r.Post("/companions/join", s.handleCompanionJoin)

			// ── P5：语音房 / 搭子 / 声音基因 ────────────────────
			r.HandleFunc("/voice/rooms", s.handleVoiceRooms)
			r.Post("/voice/seat", s.handleVoiceSeat)
			r.HandleFunc("/buddies", s.handleBuddies)
			r.Get("/me/voice-gene", s.handleVoiceGene)

			// ── P5：音乐播放器（自建源 + 平台适配层）─────────────
			r.Get("/music/platforms", s.handleMusicPlatforms)
			r.Get("/music/tracks", s.handleMusicTracks)
			r.Post("/music/bind", s.handleMusicBind)

			// ── P5：会话内实时位置共享（北斗优先标识）────────────
			r.HandleFunc("/location", s.handleLocation)

			// ── P5：第一版提过的模块，占位全部换成真实实现 ────────
			r.Get("/repos", s.handleRepos)
			r.HandleFunc("/community", s.handleCommunity)
			r.Get("/devices", s.handleDevices)
			r.Get("/questions/bank", s.handleQuestionBank)

			// ── P5：主题色云同步 / 桌面小组件数据 ─────────────────
			r.HandleFunc("/me/theme", s.handleTheme)
			r.Get("/me/widget", s.handleWidget)

			// 仍需外部资质 / SDK 的模块，明确返回 501，不假装已实现
			placeholders := map[string]string{
				"/rtc":     "实时音频传输",
				"/friends": "好友关系链",
				"/ai":      "AI 接入代理",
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
