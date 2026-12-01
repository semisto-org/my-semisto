# Per-model token pricing for Nova (ISC-107). Rates are USD per MILLION tokens,
# maintained by hand (no auto-sync in v1). Cost is computed at capture time and
# stored in USD; the EUR rate is configurable and applied at display.
class NovaPricing
  # USD per 1M tokens, by model. Falls back to DEFAULT for unknown models.
  # ISC-1166 (#1185) — Fable rejoint la table. Il coûte plus de trois fois le
  # prix d'entrée du modèle de conversation et plus de trois fois son prix de
  # sortie : c'est précisément pourquoi il est réservé à une TÂCHE (la rédaction
  # d'issue, B6) et jamais au bavardage. Sans cette ligne, un tour de Fable
  # serait facturé au tarif Sonnet par le repli — une sous-estimation silencieuse
  # de plus des deux tiers dans le tableau des coûts d'Adminland.
  RATES = {
    # 2026-09-28 — Sonnet 5 puis Sonnet 5.5 (même tarif) deviennent le modèle de
    # conversation. Sonnet 5 et 4.6 restent dans la table : les événements
    # passés gardent leur tarif réel.
    "claude-sonnet-5-5" => { input: 2.00, output: 10.00, cache_read: 0.20, cache_write: 2.50 },
    "claude-sonnet-5" => { input: 2.00, output: 10.00, cache_read: 0.20, cache_write: 2.50 },
    "claude-sonnet-4-6" => { input: 3.00, output: 15.00, cache_read: 0.30, cache_write: 3.75 },
    "claude-fable-5-1" => { input: 10.00, output: 50.00, cache_read: 0.25, cache_write: 12.50 }
  }.freeze
  DEFAULT = { input: 3.00, output: 15.00, cache_read: 0.30, cache_write: 3.75 }.freeze

  # ISC-624 — la recherche web (server tool) se facture À LA REQUÊTE, en plus des
  # tokens : 10 USD / 1000 recherches (tarif public Anthropic relevé le
  # 2026-08-21), identique quel que soit le modèle — d'où une constante et non
  # une entrée de RATES. La LECTURE de page (`web_fetch`) est sans surcoût : son
  # contenu est déjà payé en tokens d'entrée, il n'y a rien à ajouter ici.
  WEB_SEARCH_USD = 10.00 / 1_000

  # €/$ conversion rate — configurable via ENV, default 0.92.
  def self.eur_per_usd
    ENV["NOVA_EUR_PER_USD"].presence&.to_f || 0.92
  end

  def self.rates_for(model) = RATES[model] || DEFAULT

  # USD cost for a usage breakdown. cache_creation tokens are billed at the
  # cache-WRITE rate; cache_read tokens at the cache-READ rate.
  # `web_search_requests` est optionnel et vaut 0 par défaut : un appel écrit
  # avant ISC-624 rend exactement la même valeur qu'avant.
  def self.cost_usd(model:, input_tokens: 0, output_tokens: 0,
                    cache_creation_input_tokens: 0, cache_read_input_tokens: 0,
                    web_search_requests: 0)
    r = rates_for(model)
    (input_tokens.to_i * r[:input] +
     output_tokens.to_i * r[:output] +
     cache_read_input_tokens.to_i * r[:cache_read] +
     cache_creation_input_tokens.to_i * r[:cache_write]) / 1_000_000.0 +
      web_search_requests.to_i * WEB_SEARCH_USD
  end

  def self.eur(usd) = usd.to_f * eur_per_usd

  # ── #1327 (ISC-1399) — CE QUE COÛTE UNE DÉTECTION, AVANT D'EN AVOIR FAIT ──
  #
  # Michael veut pouvoir répondre à « ça va exploser le carbone ? » avec un
  # chiffre, y compris sur un hub qui n'a encore lancé aucune détection — donc
  # avant toute mesure. Ces deux nombres sont l'ordre de grandeur d'un appel,
  # et ils sont dérivés, pas devinés : une image de 1568 px de côté long coûte
  # environ 1 600 tokens d'entrée à l'API (largeur × hauteur / 750), à quoi
  # s'ajoutent le système et une palette d'une centaine de lignes ; la réponse
  # est un appel d'outil borné à douze plantes.
  #
  # C'est une ESTIMATION et elle ne sert qu'à ça : dès qu'un appel réel a été
  # facturé, l'écran affiche la moyenne mesurée à la place.
  DETECTION_INPUT_TOKENS = 2_600
  DETECTION_OUTPUT_TOKENS = 400

  def self.plant_detection_estimate_usd(model: NovaBrain::MODEL)
    cost_usd(model: model, input_tokens: DETECTION_INPUT_TOKENS, output_tokens: DETECTION_OUTPUT_TOKENS)
  end
end
