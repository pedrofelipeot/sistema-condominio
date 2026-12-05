import { existsSync, readFileSync } from "node:fs";
import { parseEnv } from "node:util";
import bcrypt from "bcryptjs";
import { PrismaPg } from "@prisma/adapter-pg";
import { PrismaClient } from "../generated/prisma/client";
import { CASAS } from "./seed-dados";

// Seed MÍNIMO para staging/produção: cria só as 20 casas e a conta de administrador.
// Não cria moradores, cobranças nem avisos de teste (para isso existe o prisma/seed.ts).
// É seguro rodar mais de uma vez: usa upsert e não altera o que já existe.

if (existsSync(".env")) {
  for (const [key, value] of Object.entries(parseEnv(readFileSync(".env", "utf8")))) {
    process.env[key] ??= value;
  }
}

const connectionString = process.env.DATABASE_URL;
if (!connectionString) throw new Error("Defina DATABASE_URL.");

const adminEmail = process.env.ADMIN_EMAIL;
const adminPassword = process.env.ADMIN_PASSWORD;
if (!adminEmail || !adminPassword) {
  throw new Error("Defina ADMIN_EMAIL e ADMIN_PASSWORD.");
}

const prisma = new PrismaClient({ adapter: new PrismaPg({ connectionString }) });

async function main() {
  for (const [numero, quartos, valorAluguel, diaVencimento] of CASAS) {
    await prisma.casa.upsert({
      where: { numero },
      update: {}, // preserva ajustes feitos pelo sistema
      create: { numero, quartos, valorAluguel, diaVencimento },
    });
  }
  console.log(`${CASAS.length} casas garantidas.`);

  await prisma.usuario.upsert({
    where: { email: adminEmail! },
    update: {},
    create: {
      nome: "Administradora",
      email: adminEmail!,
      senhaHash: await bcrypt.hash(adminPassword!, 10),
      perfil: "ADMIN",
    },
  });
  console.log(`Admin garantido: ${adminEmail}`);
}

main()
  .catch((e) => {
    console.error(e);
    process.exit(1);
  })
  .finally(async () => {
    await prisma.$disconnect();
  });
