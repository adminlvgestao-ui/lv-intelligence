import type { Config } from "tailwindcss";

// Identidade visual PROVISÓRIA do LV Intelligence (paleta definitiva será definida depois).
const config: Config = {
  content: ["./src/**/*.{ts,tsx}"],
  theme: {
    extend: {
      colors: {
        lv: {
          900: "#07121F",
          800: "#0B1F33",
          700: "#122C47",
          600: "#1B3F63",
          500: "#2A5A8A",
          accent: "#22D3C5",
          blue: "#1E6FD9",
          text: "#E6EEF7",
          muted: "#8FA6BF",
        },
      },
      fontFamily: {
        sans: ["Inter", "system-ui", "Segoe UI", "Roboto", "sans-serif"],
      },
    },
  },
  plugins: [],
};
export default config;
