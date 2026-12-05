import { readFileSync, existsSync } from "node:fs";
import { parseEnv } from "node:util";

export function assertTestDatabaseIsIsolated(): void {
  if (process.env.CI === "true") return;
  if (!existsSync(".env.test")) {
    throw new Error("Tests require .env.test to verify the test database host.");
  }
  if (!existsSync(".env")) return;

  const testDatabaseUrl = parseEnv(readFileSync(".env.test", "utf8")).DATABASE_URL;
  const localDatabaseUrl = parseEnv(readFileSync(".env", "utf8")).DATABASE_URL;
  if (!testDatabaseUrl || !localDatabaseUrl) return;

  // Compara servidor + porta + nome do banco: com PostgreSQL local o host é o mesmo (localhost),
  // então o que separa o banco de testes do banco real é o nome do banco ou a porta.
  const identificar = (url: string) => {
    const { hostname, port, pathname } = new URL(url);
    return `${hostname.toLowerCase()}:${port || "5432"}${pathname}`;
  };

  let testDb: string;
  let localDb: string;
  try {
    testDb = identificar(testDatabaseUrl);
    localDb = identificar(localDatabaseUrl);
  } catch {
    throw new Error("Could not verify database isolation between .env.test and .env.");
  }

  if (testDb === localDb) {
    throw new Error("Tests blocked: DATABASE_URL in .env.test points to the same database as .env.");
  }
}
