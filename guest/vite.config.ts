import { svelte } from "@sveltejs/vite-plugin-svelte";
import { defineConfig } from "vite";

// Збирає сторінку в guest/dist, звідки її роздає сервер.
export default defineConfig({ plugins: [svelte()] });
