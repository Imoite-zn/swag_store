# Port already in use

`docker compose up` stops with one of these when another program on your
computer is using a port that Mezens needs:

```
Bind for 0.0.0.0:5432 failed: port is already allocated
failed to bind host port 0.0.0.0:8080/tcp: address already in use
```

| | Port on your computer | Setting |
|---|---|---|
| API | 8080 | `API_PORT` |
| Database | 5433 | `DB_PORT` |

The database used to be on 5432, PostgreSQL's usual port, which clashed with
other databases. If an error still mentions 5432, run `git pull`.

## Use another port

1. In the `backend` folder, add the port to a file called `.env`. Set only the
   one that clashes. Git ignores this file, so it stays on your computer.

   ```
   API_PORT=8090
   ```

2. Start again, from the same folder:

   ```
   docker compose up --build -d
   ```

3. Open `http://localhost:8090/healthz`. It should show `{"status":"ok"}`.

4. If you changed `API_PORT`, tell the app each time you run it, from the main
   folder:

   ```
   flutter run -d chrome --dart-define=API_URL=http://localhost:8090
   ```

`DB_PORT` only matters to programs on your computer, such as the backend tests
(`TEST_DATABASE_URL`). The API reaches the database inside Docker, where the
ports never change.

## Or free the port

See what is using it, and stop that if you don't need it:

```
sudo ss -ltnp 'sport = :8080'       # any program (Linux)
docker ps --filter publish=8080     # a container
```
