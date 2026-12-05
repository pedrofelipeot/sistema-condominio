import { afterAll, describe, expect, it, vi } from "vitest";

// connection() só funciona dentro de uma requisição do Next; aqui basta que não bloqueie.
vi.mock("next/server", async (importOriginal) => {
  const original = await importOriginal<typeof import("next/server")>();
  return { ...original, connection: async () => {} };
});

import { GET as healthGet } from "@/app/api/health/route";
import { prisma } from "@/lib/prisma";

describe("GET /api/health", () => {
  afterAll(async () => {
    await prisma.$disconnect();
  });

  it("responde 200 quando o banco está acessível e não exige login", async () => {
    const res = await healthGet();
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual({ status: "ok", banco: "ok" });
  });

  it("responde 503 quando o banco falha, sem expor detalhes do erro", async () => {
    const spy = vi.spyOn(prisma, "$queryRaw").mockRejectedValueOnce(new Error("conexao recusada"));
    const erroNoLog = vi.spyOn(console, "error").mockImplementation(() => {});

    const res = await healthGet();
    expect(res.status).toBe(503);
    const corpo = await res.json();
    expect(corpo).toEqual({ status: "erro", banco: "indisponivel" });
    expect(JSON.stringify(corpo)).not.toContain("conexao recusada");

    spy.mockRestore();
    erroNoLog.mockRestore();
  });
});
