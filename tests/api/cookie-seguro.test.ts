import { afterEach, describe, expect, it, vi } from "vitest";

const { definidos } = vi.hoisted(() => ({ definidos: [] as { nome: string; opcoes: { secure?: boolean } }[] }));
vi.mock("next/headers", () => ({
  cookies: async () => ({
    set: (nome: string, _valor: string, opcoes: { secure?: boolean }) => definidos.push({ nome, opcoes }),
    get: () => undefined,
    delete: () => {},
  }),
}));

import { criarSessao } from "@/lib/sessao";

async function secureCom(env: { NODE_ENV: string; COOKIE_SECURE?: string }) {
  definidos.length = 0;
  vi.stubEnv("NODE_ENV", env.NODE_ENV);
  if (env.COOKIE_SECURE === undefined) vi.stubEnv("COOKIE_SECURE", "");
  else vi.stubEnv("COOKIE_SECURE", env.COOKIE_SECURE);
  await criarSessao(1, "ADMIN");
  return definidos[0].opcoes.secure;
}

describe("cookie de sessão: flag secure", () => {
  afterEach(() => vi.unstubAllEnvs());

  it("em produção, sem COOKIE_SECURE, fica secure (comportamento padrão)", async () => {
    expect(await secureCom({ NODE_ENV: "production" })).toBe(true);
  });

  it("COOKIE_SECURE=false desliga o secure (ambiente HTTP sem certificado)", async () => {
    expect(await secureCom({ NODE_ENV: "production", COOKIE_SECURE: "false" })).toBe(false);
  });

  it("COOKIE_SECURE=true liga o secure mesmo fora de produção", async () => {
    expect(await secureCom({ NODE_ENV: "development", COOKIE_SECURE: "true" })).toBe(true);
  });

  it("fora de produção, sem COOKIE_SECURE, não é secure", async () => {
    expect(await secureCom({ NODE_ENV: "development" })).toBe(false);
  });
});
