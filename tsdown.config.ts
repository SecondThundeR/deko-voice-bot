import { defineConfig } from "tsdown";

export default defineConfig({
    entry: ["src/main.ts", "src/backup-cron.ts"],
    target: "node26",
    sourcemap: true,
    minify: true,
    dts: false,
});
