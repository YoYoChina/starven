FROM golang:1.22-alpine AS build
WORKDIR /src
COPY . .
# 国内 ECS 走 proxy.golang.org 常超时，换国内模块代理；direct 作兜底
ENV GOPROXY=https://goproxy.cn,direct
RUN go mod tidy && CGO_ENABLED=0 GOOS=linux go build -trimpath -o /out/starven ./cmd/starven

FROM alpine:3.20
RUN apk add --no-cache ca-certificates tzdata
ENV TZ=Asia/Shanghai
COPY --from=build /out/starven /usr/local/bin/starven
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- http://127.0.0.1:8080/api/health || exit 1
CMD ["starven"]
