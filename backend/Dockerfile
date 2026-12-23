FROM golang:1.27 AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 go build -trimpath -o /api ./cmd/api

# Alpine has a shell, which running "/api make-staff" on a host needs. Render's
# shell also needs a private ~/.ssh and an account that isn't locked; "*" means
# no password works.
FROM alpine:3
RUN adduser -D -s /bin/sh mezens && echo 'mezens:*' | chpasswd -e \
    && install -d -m 0700 -o mezens -g mezens /home/mezens/.ssh
COPY --from=build /api /api
USER mezens
EXPOSE 8080
ENTRYPOINT ["/api"]
