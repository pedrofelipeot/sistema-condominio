import { connection, NextResponse } from "next/server";
import { prisma } from "@/lib/prisma";

// Verificação de saúde: usada pelo Docker (healthcheck), pelo Zabbix e pelo Postman.
// Pública, sem dados sensíveis: só informa se o app e o banco estão respondendo.
export async function GET() {
  await connection(); // força execução a cada requisição (nunca vira página estática)

  try {
    await prisma.$queryRaw`SELECT 1`;
    return NextResponse.json({ status: "ok", banco: "ok" });
  } catch (error) {
    console.error("Health check: banco indisponível.", error);
    return NextResponse.json({ status: "erro", banco: "indisponivel" }, { status: 503 });
  }
}
