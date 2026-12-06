import { defineConfig } from "tsdown";

export default defineConfig({
    entry: {
        main: "src/main.ts",
        "backup-cron": "src/backup-cron.ts",
    },
    format: "esm",
    fixedExtension: true,
    sourcemap: true,
    minify: true,
    dts: false,
});
