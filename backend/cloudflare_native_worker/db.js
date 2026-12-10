import { Client } from "pg";

export function createDatabaseClient(env) {
  const connectionString = env.HYPERDRIVE?.connectionString;
  if (!connectionString) {
    throw new Error("Hyperdrive binding HYPERDRIVE is not configured");
  }

  return new Client({
    connectionString,
    connectionTimeoutMillis: 5_000,
    query_timeout: 8_000,
    statement_timeout: 8_000,
    application_name: "loopin-native-worker",
  });
}

export async function withDatabase(env, operation) {
  const client = createDatabaseClient(env);
  await client.connect();
  try {
    return await operation(client);
  } finally {
    await client.end().catch((error) => {
      console.error("PostgreSQL client close failed", {
        name: error?.name ?? "Error",
        code: error?.code ?? "unknown",
      });
    });
  }
}
