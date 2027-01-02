export const clientServices = [
  { value: "ronda", label: "Ronda" },
  { value: "monitoramento", label: "Monitoramento" },
  { value: "escolta", label: "Escolta" },
  { value: "posto_fixo", label: "Posto fixo" },
  { value: "evento_extra", label: "Evento / extra" },
  { value: "projeto_seguranca", label: "Projeto de segurança" },
] as const;

export type ClientService = (typeof clientServices)[number]["value"];
