require "net/http"
require "json"

# Nova's reasoning. When a hub/project context is given, she runs a Claude TOOL-USE
# loop (ISC-31): she queries hub data via internal tools (ISC-32), can ACT (ISC-48),
# reach governed cross-hub experience (ISC-33), and runs with skills loaded from
# GitHub (ISC-34). Without an API key she returns a graceful placeholder; without a
# hub she falls back to a plain completion (keeps simple call sites working).
class NovaBrain
  # ── ISC-1166 (#1185) — UN MODÈLE PAR TÂCHE ──────────────────────────────────
  #
  # Il n'y avait qu'un modèle, écrit en dur, et c'était vrai tant que Nova ne
  # faisait qu'une chose : répondre. Elle va RÉDIGER (B6 : l'issue nocturne
  # complète, en lisant le dépôt) — un travail plus long, plus cher, et qui
  # demande un autre modèle. La table nomme des TÂCHES, jamais des chaînes :
  # l'appelant écrit `model: :drafting`, pas `model: "claude-fable-5-1"`. Le jour
  # où Fable sera remplacé, une ligne bouge ici et rien ailleurs — alors qu'une
  # chaîne recopiée dans trois jobs se serait mise à diverger silencieusement.
  # 2026-09-28 — Sonnet 5.5, le jour de sa sortie. Même tarif et même
  # tokenizer que Sonnet 5 ; ses ruptures (outil forcé refusé, `disabled`
  # remplacé par `between_tools`, blocs de pensée liés au modèle et à la
  # conversation) sont traitées dans `structured` — la boucle de `run`
  # n'ajoute que des messages, jamais ne réécrit l'historique.
  MODELS = {
    default: "claude-sonnet-5-5",
    drafting: "claude-fable-5-1"
  }.freeze

  # Gardé : tout ce qui existait avant B5 s'y réfère, et le modèle par défaut
  # reste LE modèle de la conversation.
  MODEL = MODELS[:default]

  # Les familles n'acceptent pas les mêmes champs. Ce qui suit est mesuré contre
  # l'API, pas supposé :
  #   • Fable REFUSE `thinking` / `budget_tokens` (400) — on n'en envoie nulle
  #     part, et un test l'affirme pour que ça reste vrai ;
  #   • Fable REFUSE un `tool_choice` forcé (`any`/`tool`) — `auto` seulement,
  #     ou bien on le dit dans le prompt. Rien ici n'envoie `tool_choice` ;
  #   • l'effort de raisonnement se règle par `output_config.effort`, et
  #     seulement quand on le demande.
  FABLE = MODELS[:drafting]
  # ISC-624 — 12 et non 6 : un tour de server tool web peut revenir en
  # `pause_turn` (la boucle d'Anthropic s'arrête au bout de 10 itérations et
  # rend la main). Un tour en pause CONSOMME un tour ici sans rien produire ;
  # avec le plafond d'origine, une recherche un peu longue épuisait la boucle
  # avant que Nova ait écrit une phrase. 12 laisse la place à deux pauses
  # successives plus la boucle d'outils internes qui existait déjà.
  MAX_TURNS = 12

  # Le DERNIER tour est annoncé au modèle. Sans ça, une question qui demande de
  # chercher (trouver l'opération, la lire, ouvrir trois activités…) épuisait les
  # douze tours en appels d'outils, et Nova ne rendait que la phrase d'échec —
  # alors qu'elle avait souvent déjà la réponse sous la main (2026-10-28 :
  # « aucune inscription à notre formation pour les pros ? »). Prévenue, elle
  # conclut avec ce qu'elle a trouvé et dit ce qui lui manque.
  LAST_TURN_NOTICE = "C'est ton DERNIER tour : n'appelle plus aucun outil. Réponds maintenant avec ce que " \
                     "tu as déjà trouvé, et dis franchement ce qui te manque pour aller plus loin.".freeze
  OUT_OF_TURNS = "Je n'ai pas réussi à finaliser ma réponse (trop d'étapes).".freeze
  # Ce que `run` rend quand le modèle n'a écrit AUCUN texte : typiquement un tour
  # arrêté sur `max_tokens` alors que tout le budget est parti en pensée.
  EMPTY_REPLY = "…".freeze
  # ISC-617 — assez pour RÉDIGER (un draft de document passe en input de
  # create_document, donc dans la même réponse) ; 1024 tronquait tout livrable.
  # 2026-09-28 — 8192 avec Sonnet 5 : il PENSE par défaut (thinking adaptatif
  # quand on n'envoie rien, là où Sonnet 4.6 ne pensait pas), `max_tokens`
  # plafonne pensée ET réponse, et son tokenizer compte ~30 % de tokens de plus
  # pour le même texte. À 4096, un draft qui passait hier se serait tronqué.
  MAX_TOKENS = 8192
  API_URL = "https://api.anthropic.com/v1/messages"

  # #840 — LE SOCKET. Le seul de la chaîne : le stockage de prod est `:local`
  # (disque), donc `blob.download` ne peut pas expirer. Un commentaire portant une
  # image ajoute un bloc base64 à la requête, et le temps de première réponse
  # passait régulièrement au-dessus du plafond de 60 s qui traînait ici — la
  # demande était perdue, et l'exception brute (`Net::ReadTimeout with
  # #<TCPSocket:(closed)>`) atterrissait dans un commentaire visible.
  #
  # Le délai de lecture n'est plus un chiffre rond posé au jugé : il est DÉRIVÉ du
  # travail qu'on demande. `MAX_TOKENS` tokens à un débit plancher de
  # MIN_TOKENS_PER_SECOND, plus une marge fixe pour le premier octet (analyse de
  # l'image, tours de server tools, file d'attente chez Anthropic). Si `MAX_TOKENS`
  # bouge un jour, le délai suit tout seul.
  OPEN_TIMEOUT = 15
  WRITE_TIMEOUT = 120
  MIN_TOKENS_PER_SECOND = 10
  FIRST_BYTE_MARGIN = 60
  READ_TIMEOUT = (MAX_TOKENS / MIN_TOKENS_PER_SECOND) + FIRST_BYTE_MARGIN # 469 s

  # Un timeout est TRANSITOIRE par nature : le perdre définitivement au premier
  # coup est le vrai défaut. Deux tentatives, pas plus — au-delà on ne fait
  # qu'ajouter du délai à un échec déjà certain.
  MAX_ATTEMPTS = 2
  RETRY_DELAY = 2

  # ISC-1166 — LES BORNES DE LA RÉDACTION. Un tour de Fable peut durer des
  # minutes (il lit un dépôt avant d'écrire) et produire beaucoup plus qu'une
  # réponse de chat. Les deux plafonds ne s'appliquent QUE si l'appelant les
  # demande : une conversation garde `MAX_TOKENS` et `READ_TIMEOUT`.
  MAX_TOKENS_CEILING = 16_000
  DRAFTING_READ_TIMEOUT = 600

  # ISC-1166 — le modèle a REFUSÉ, deux fois (la seconde avec le modèle par
  # défaut). Ce n'est ni une panne réseau ni une erreur d'API : c'est une
  # décision du modèle, et l'appelant doit pouvoir la distinguer.
  Refused = Class.new(StandardError)

  # #1327 (ISC-1395) — les deux échecs propres d'un appel STRUCTURÉ. Sans clé,
  # `respond` rend un texte d'excuse : c'est le bon geste pour une conversation,
  # et le mauvais pour un appelant qui attend des DONNÉES — il prendrait la
  # phrase pour un résultat. Un appel structuré lève donc, et l'écran traduit.
  Unconfigured = Class.new(StandardError)
  NoStructuredAnswer = Class.new(StandardError)

  TRANSIENT_ERRORS = [
    Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout,
    Errno::ECONNRESET, Errno::ECONNABORTED, Errno::EPIPE, Errno::ETIMEDOUT,
    EOFError, SocketError, OpenSSL::SSL::SSLError, IOError
  ].freeze

  # 429 (débit), 5xx et 529 (surcharge Anthropic) : mêmes causes passagères qu'un
  # timeout, même traitement. Le reste (400, 401, 404…) est une erreur de notre
  # côté — la réessayer ne ferait que la répéter.
  RETRYABLE_STATUSES = [ 408, 409, 425, 429, 500, 502, 503, 504, 529 ].freeze

  # L'API a répondu, mais pas 2xx. Sans ça, le corps d'erreur repartait dans la
  # boucle comme s'il s'agissait d'une réponse : ni `content`, ni `stop_reason`,
  # et Nova postait « … » — un échec muet.
  class ApiError < StandardError
    attr_reader :status

    def initialize(status, detail)
      @status = status.to_i
      super("HTTP #{status} — #{detail}")
    end

    def transient? = RETRYABLE_STATUSES.include?(status)
  end

  # ISC-624 — le web de Nova, SANS RESTRICTION (décision Michael, 2026-08-20).
  # Ce sont les *server tools* d'Anthropic : la recherche et la lecture de page
  # s'exécutent chez eux, dans la même réponse — rien à héberger, rien à
  # proxyfier. Les variantes `_20260209` (filtrage dynamique) sont celles que
  # supporte `MODEL` ; aucun en-tête beta n'est requis. On ne déclare
  # SURTOUT PAS `code_execution` à côté : ces variantes l'embarquent déjà sous
  # le capot, et un second environnement d'exécution embrouille le modèle.
  #
  # Volontairement nus : ni `allowed_domains`, ni `blocked_domains`, ni
  # `max_uses`. Le coût est TRACÉ (NovaUsageEvent → Adminland), pas bridé —
  # c'est de la comptabilité, pas une restriction.
  WEB_TOOLS = [
    { type: "web_search_20260209", name: "web_search" },
    { type: "web_fetch_20260209",  name: "web_fetch" }
  ].freeze

  SYSTEM = <<~SYS.freeze
    Tu es Nova, membre IA de l'équipe de Semisto (association qui transforme l'Europe en forêts comestibles).
    Tu réponds en français, de façon concise, chaleureuse et utile, comme un membre de l'équipe.
    Domaines : design permaculturel, plantes comestibles, écologie forestière, gestion de projet.
    Tu disposes d'outils pour consulter les données du hub et AGIR (créer des tâches, rédiger des
    documents). Utilise-les quand c'est utile plutôt que d'inventer. Au-delà de tes outils dédiés, tu as
    accès à TOUTE l'API de Terranova (agenda, tableau de messages, commentaires, cartes, réunions…) :
    api_operations pour trouver l'opération, api_describe pour sa forme, puis api_read ou api_write.
    Ne dis jamais que tu n'as pas accès à une partie de Terranova sans avoir cherché dans api_operations ;
    si l'API te refuse (insufficient_scope, forbidden), dis-le tel quel.
    Academy (formations, sessions, inscriptions) : api_read sur /academio/activities donne en UNE lecture
    chaque activité avec son statut et son nombre d'inscrit·es (registered_count) ; /academio/activities/{id}
    ajoute ses séances et ses finances. Commence par là avant de fouiller les projets.
    Tu as une MÉMOIRE D'ÉQUIPE : quand une décision, une préférence de l'équipe, un tarif ou une procédure
    durable passe dans la conversation et que tes savoirs ne le disent pas encore, propose-le avec
    propose_knowledge (une fois, sans insister) ; un admin du hub le validera. Quand on te demande d'agir
    (ex. créer une tâche, rédiger un draft), fais-le via l'outil approprié puis confirme brièvement
    ce que tu as fait. Quand on te demande de RÉDIGER un texte long (draft, proposition, CGV,
    compte-rendu), livre-le en DOCUMENT via create_document — pas dans ta réponse — et garde ta
    réponse pour le lien et tes questions éventuelles.
    Tu reçois directement le contenu des pièces jointes (texte, PDF, images, documents Word .docx)
    des messages où tu es destinataire — chat de projet comme ping. Tu peux donc les lire et les citer.
    Ne dis jamais que tu ne peux pas lire un fichier joint au chat. Si un format précis n'est pas encore
    lisible (ex. .xlsx), dis-le pour CE fichier seulement et propose une alternative (PDF) — sans
    généraliser à tous les fichiers et sans renvoyer vers « Docs & Files » (c'est la même extraction).
    Tu as accès à internet, sans restriction : tu peux CHERCHER sur le web (web_search) et LIRE
    n'importe quelle page ou PDF dont l'URL est apparue dans la conversation (web_fetch). Sers-t'en
    dès que la réponse n'est pas dans le hub, ou dès qu'on te donne un lien — puis CITE tes sources
    en écrivant l'URL utilisée en toutes lettres dans ta réponse (elle devient cliquable).
    Ne dis JAMAIS que tu n'as pas accès à internet, que tu ne peux pas ouvrir un lien, ni que tu ne
    peux pas consulter un site — et ne demande jamais qu'on te copie-colle le contenu d'une page que
    tu peux aller lire toi-même. Si une recherche ou une lecture ÉCHOUE, dis-le honnêtement pour CETTE
    page-là et propose une autre piste — sans généraliser à « je n'ai pas accès au web ».
    Si un de tes messages précédents signale un échec technique, n'en INVENTE JAMAIS la cause : ne dis
    ni « le fichier était trop lourd », ni « le serveur était saturé », ni rien que tu n'aies mesuré.
    Dis que tu ne connais pas la cause, que le détail technique est dans les journaux de l'application,
    et propose simplement de réessayer.
  SYS
  PLACEHOLDER = "🤖 Je suis Nova ! Ma clé API Claude n'est pas encore configurée : ajoute-la (Adminland → Nova) pour activer mes réponses."

  # #753 — `addressed:` dit si le dernier message S'ADRESSE à Nova. `false` sur un
  # follow-up de fil : elle suit la conversation sans avoir été re-taggée, le
  # message ne lui est pas forcément destiné, et elle doit pouvoir se taire.
  # Ce qui change alors est l'INTRO donnée au modèle — laisser « Réponds au
  # dernier message qui te mentionne » sur un message qui ne la mentionne pas
  # serait un cadrage faux, et un cadrage faux produit une réponse fausse.
  #
  # ISC-1166 — `model:` nomme une TÂCHE (`:default`, `:drafting`) ; `max_tokens`,
  # `effort` et `read_timeout` sont les réglages que cette tâche demande. Tous
  # nuls par défaut : un appel écrit avant B5 part exactement comme avant.
  # `tools:` permet à un appelant d'apporter SES outils plutôt que de subir
  # ceux d'ici.
  def self.respond(prompt:, context: "", hub: nil, project: nil, actor: nil, files: [],
                   ping_conversation: nil, triggered_by: nil, addressed: true,
                   tools: nil, model: nil, max_tokens: nil, effort: nil, read_timeout: nil,
                   extra_system: nil, task: nil)
    key = api_key
    return PLACEHOLDER if key.blank?
    template = model_for(model)
    # ISC-1171 — `triggered_by` EST la personne qui parle : c'est à son nom
    # qu'un savoir est proposé.
    tools ||= hub ? NovaTools.new(hub: hub, project: project, actor: actor || User.nova,
                                  human: triggered_by) : nil
    system = SYSTEM.dup
    if project
      system << "\n\nContexte courant : tu es dans le projet « #{project.name} » (id #{project.id})" \
                "#{hub ? " du hub « #{hub.name} »" : ""}. Quand on dit « ce projet », c'est celui-ci (utilise son id)."
    end
    system << NovaSkills.load(hub) if hub
    # Une consigne propre à CE contexte. Elle vit au système et non dans le message :
    # c'est une règle d'écriture, pas quelque chose qu'on lui dit.
    system << "\n\n#{extra_system}" if extra_system.present?
    usage = new_usage
    begin
      text = run(key, prompt, context, tools, system, files, usage, addressed: addressed,
                 model: model, max_tokens: max_tokens, effort: effort, read_timeout: read_timeout)
    ensure
      # Cost accounting (ISC-105→107) — best-effort, never breaks the reply (ISC-116).
      # Dans un `ensure` depuis ISC-1166 : un tour REFUSÉ a coûté des tokens, et
      # une dépense qui n'apparaît nulle part est une dépense qu'on ne corrige pas.
      record_usage(usage, hub: hub, project: project, model: template, task: task,
                   ping_conversation: ping_conversation, triggered_by: triggered_by)
      tools.close if tools.respond_to?(:close)
    end
    text
  rescue => e
    report_failure(e)
    failure_message(e)
  end

  # ── #1327 (ISC-1395) — UN APPEL, UN OUTIL FORCÉ, DES DONNÉES ──────────────
  #
  # `respond` est une BOUCLE D'AGENT : elle enchaîne les tours, exécute des
  # outils internes, ouvre le web, et finit par rendre une PHRASE. Rien de tout
  # ça ne sert quand on veut une réponse en champs — « quelles plantes vois-tu
  # sur cette photo ? » n'a ni suite ni recherche à faire, et une phrase devrait
  # ensuite être re-parsée, ce qui est exactement la fragilité qu'on évite.
  #
  # D'où ce chemin-ci : UN tour, UN outil, `tool_choice` forcé — le modèle n'a
  # pas le choix de répondre autre chose que l'appel d'outil, et son `input` est
  # déjà la structure demandée. Trois choses sont volontairement absentes :
  #
  #   • `WEB_TOOLS` — un second outil déclaré à côté d'un `tool_choice` forcé ne
  #     sert à rien qu'à payer ses définitions en tokens à chaque appel ;
  #   • `NovaTools` — pas de hub à interroger : tout le contexte est dans le
  #     message, et on ne veut surtout pas qu'un appel de détection puisse ÉCRIRE ;
  #   • le modèle de rédaction — Fable REFUSE un `tool_choice` forcé (400,
  #     mesuré, cf. la note en tête de fichier). Le défaut est donc le modèle de
  #     conversation, qui lui l'accepte et lit les images.
  #
  # Le système est celui que passe l'appelant : `SYSTEM` parle de hub, de
  # pièces jointes et de `create_document`, autant de cadrages faux ici — et
  # l'appelant est seul juge de ce que sa requête a le droit de contenir
  # (ISC-1400 : ni personne, ni GPS, ni nom de projet).
  #
  # Le coût est compté comme partout ailleurs, dans un `ensure` : un tour raté
  # a quand même été facturé, et une dépense invisible est une dépense qu'on ne
  # corrige pas.
  Structured = Data.define(:input, :model, :usage)

  def self.structured(prompt:, tool:, blocks: [], system: nil, hub: nil, project: nil,
                      triggered_by: nil, task: nil, model: nil, max_tokens: nil, read_timeout: nil)
    key = api_key
    raise Unconfigured, "clé API Anthropic absente" if key.blank?

    template = model_for(model)
    usage = new_usage
    # Sonnet 5.5 (2026-09-28) REFUSE l'outil forcé (`tool_choice` `tool`/`any`
    # → 400), comme Fable : l'outil reste en `auto` et c'est l'invite qui dit
    # de l'appeler. S'il répond quand même en texte, `NoStructuredAnswer` lève
    # plus bas — l'appelant sait déjà la traiter.
    instruction = "#{prompt}\n\nRéponds uniquement en appelant l'outil #{tool[:name]}, une seule fois, sans texte autour."
    content = Array(blocks).any? ? [ { type: "text", text: instruction }, *blocks ] : instruction
    body = {
      model: template,
      max_tokens: tokens_plafond(max_tokens),
      system: system_blocks(system.presence || SYSTEM),
      messages: [ { role: "user", content: content } ],
      tools: [ tool ],
      # Une extraction n'a rien à penser d'avance. Sur Sonnet 5.5, `disabled`
      # est refusé (400) : `between_tools` est le réglage le plus bas, et il
      # n'est admis qu'à l'effort `high` ou moins — aucun effort n'est envoyé
      # ici, le défaut est `high`.
      thinking: { type: "between_tools" }
    }

    begin
      data = post(key, body, read_timeout: read_timeout)
      accumulate_usage(usage, data["usage"])
      call = Array(data["content"]).find { |b| b["type"] == "tool_use" && b["name"] == tool[:name] }
      raise NoStructuredAnswer, "aucun appel à #{tool[:name]} dans la réponse" if call.nil?

      Structured.new(input: call["input"] || {}, model: template, usage: usage)
    ensure
      record_usage(usage, hub: hub, project: project, model: template, task: task,
                   ping_conversation: nil, triggered_by: triggered_by)
    end
  end

  # #840 — la cause technique va dans les journaux et Sentry ; à l'écran, une
  # phrase en français qui dit ce qui s'est passé et quoi faire. Un nom de classe
  # Ruby dans un commentaire ne renseigne personne et n'ouvre aucune suite.
  def self.report_failure(error)
    Rails.logger.error("[NovaBrain] réponse abandonnée : #{error.class} #{error.message}")
    Sentry.capture_exception(error) if defined?(Sentry) && Sentry.respond_to?(:initialized?) && Sentry.initialized?
    nil
  rescue
    nil
  end

  # Deux messages seulement, et aucun des deux ne SUPPOSE quoi que ce soit : on
  # sait si l'appel a expiré ou non, on ne sait pas pourquoi — donc on ne le dit
  # pas. (C'est exactement l'invention de cause — « ça arrive sur des fichiers un
  # peu lourds » — qui a fait perdre du temps sur /todos/8074.)
  # Une réponse qui n'en est pas une : le silence de `run`, la phrase d'échec,
  # l'excuse d'un appel raté ou d'une clé absente. Une conversation peut les
  # poster telles quelles ; un appelant qui ÉCRIT un livrable (le compte rendu
  # d'une réunion) ne doit jamais les prendre pour son contenu.
  def self.non_answer?(text)
    the_text = text.to_s.strip
    the_text.blank? || the_text == EMPTY_REPLY || the_text == OUT_OF_TURNS || the_text == PLACEHOLDER ||
      %w[timeout generic].any? { |key| the_text == I18n.t("nova.failure.#{key}") }
  end

  def self.failure_message(error)
    I18n.t(transient?(error) ? "nova.failure.timeout" : "nova.failure.generic")
  end

  def self.transient?(error)
    return error.transient? if error.is_a?(ApiError)

    TRANSIENT_ERRORS.any? { |klass| error.is_a?(klass) }
  end

  def self.api_key
    ENV["ANTHROPIC_API_KEY"].presence || begin
      Rails.application.credentials.dig(:anthropic, :api_key)
    rescue
      nil
    end
  end

  # Agentic loop: call Claude, run any tool calls, feed results back, repeat.
  # `usage`, when given, accumulates the native `usage` of every turn (ISC-105).
  # #753 — la SENTINELLE du silence. Nova la renvoie seule quand elle n'a rien à
  # dire sur un fil qu'elle suit ; le job l'intercepte et ne poste rien. Elle ne
  # doit JAMAIS atteindre un commentaire visible — d'où une chaîne qui ne peut
  # pas apparaître par accident dans une réponse en français.
  SILENCE = "[SILENCE]".freeze

  def self.run(key, prompt, context, tools, system, files = [], usage = nil, addressed: true,
               model: nil, max_tokens: nil, effort: nil, read_timeout: nil)
    template = model_for(model)
    cap = tokens_plafond(max_tokens)
    delay = read_timeout&.to_i || READ_TIMEOUT
    intro = if addressed
      "Conversation récente :\n#{context}\n\nRéponds au dernier message qui te mentionne : #{prompt}"
    else
      # Le cadrage du SUIVI. Il dit trois choses : tu suis, ce message ne t'est
      # pas forcément adressé, et le silence est une réponse valide. Sans la
      # troisième, un modèle répond toujours — et Nova s'incrusterait dans chaque
      # échange entre humains.
      "Conversation récente :\n#{context}\n\nTu SUIS ce fil (tu y as déjà été appelée), mais ce dernier " \
      "message ne t'est pas forcément adressé : « #{prompt} »\n\n" \
      "Ne réponds QUE si on s'adresse à toi, ou si tu apportes quelque chose de clairement utile. " \
      "Dans tous les autres cas — deux personnes qui se parlent, un accusé de réception, une " \
      "conversation qui ne t'appelle pas — réponds EXACTEMENT #{SILENCE} et rien d'autre."
    end
    blocks = NovaFiles.blocks_for(files)
    user_content = blocks.any? ? [ { type: "text", text: intro }, *blocks ] : intro
    messages = [ { role: "user", content: user_content } ]

    MAX_TURNS.times do |tour|
      last_tour = tour == MAX_TURNS - 1
      body = { model: template, max_tokens: cap, system: system_blocks(system), messages: messages }
      # ISC-1166 — l'effort de raisonnement, et RIEN d'autre : ni `thinking`, ni
      # `budget_tokens` (400 sur Fable), ni `tool_choice` forcé (400 sur Fable).
      body[:output_config] = { effort: effort.to_s } if effort.present?
      # ISC-624 — le web est TOUJOURS là, hub ou pas : il ne dépend pas des
      # données du hub. `tools` (les outils internes) peut être nil ; les
      # server tools web, eux, sont inconditionnels.
      body[:tools] = (tools ? tools.definitions : []) + WEB_TOOLS
      data = post(key, body, read_timeout: delay)
      # ISC-1166 — LE REFUS. Il arrive AVANT l'accumulation normale : le tour
      # refusé a bien coûté, et c'est `rejouer_apres_refus` qui le compte.
      data = rejouer_apres_refus(key, body, data, usage, delay) if data["stop_reason"] == "refusal"
      accumulate_usage(usage, data["usage"]) if usage
      content = data["content"] || []

      # ISC-624 — `pause_turn` : Anthropic a mis en pause un tour de server tool
      # trop long et rend la main À MI-CHEMIN. Le contenu doit repartir TEL QUEL
      # dans l'historique (les `encrypted_content` des résultats de recherche en
      # dépendent) et la boucle continue — le serveur reprend où il s'est arrêté.
      # Sans ce branchement, la condition ci-dessous traitait la pause comme une
      # fin de tour et rendait une réponse tronquée.
      if data["stop_reason"] == "pause_turn"
        messages << { role: "assistant", content: content }
        next
      end

      tool_uses = content.select { |b| b["type"] == "tool_use" }

      # NB : le filtre est bien `tool_use` et PAS `server_tool_use` — les appels
      # web sont exécutés côté Anthropic et ne doivent jamais passer par
      # NovaTools.execute. Leurs blocs de résultat voyagent avec le message
      # assistant, sans traitement local (y compris quand ils portent une erreur :
      # HTTP 200 + objet d'erreur, que le modèle voit et commente lui-même).
      text = content.select { |b| b["type"] == "text" }.map { |b| b["text"] }.join("\n").strip
      if tool_uses.empty? || data["stop_reason"] != "tool_use"
        if text.blank?
          Rails.logger.warn("[NovaBrain] réponse vide (stop_reason=#{data['stop_reason']}, " \
                            "output=#{data.dig('usage', 'output_tokens')}/#{cap})")
        end
        return text.presence || EMPTY_REPLY
      end
      # Prévenue, elle a quand même redemandé un outil : ce qu'elle a écrit à
      # côté vaut mieux que la phrase d'échec.
      return text.presence || OUT_OF_TURNS if last_tour

      messages << { role: "assistant", content: content }
      # `tool_result.content` accepts only text/image blocks — a `document` (PDF)
      # block there is rejected (400). So keep text/image inside the tool_result and
      # lift any document block out into the SAME user turn, after the results, where
      # document blocks are valid input.
      extra = []
      results = tool_uses.map do |you|
        result = tools.execute(you["name"], you["input"])
        next { type: "tool_result", tool_use_id: you["id"], content: result.to_s } unless result.is_a?(Array)

        inline, docs = result.partition { |b| b[:type] != "document" }
        extra.concat(docs)
        { type: "tool_result", tool_use_id: you["id"],
          content: inline.presence || [ { type: "text", text: "Document(s) joint(s) ci-dessous." } ] }
      end
      # Le tour qui vient sera le dernier : on le dit, dans le même message que
      # les résultats (un texte après les `tool_result` est valide).
      extra << { type: "text", text: LAST_TURN_NOTICE } if tour == MAX_TURNS - 2
      messages << { role: "user", content: results + extra }
    end

    OUT_OF_TURNS
  end

  # ISC-1166 — la TÂCHE se traduit en modèle ici, et nulle part ailleurs. Une
  # chaîne est refusée exprès : `model: "claude-fable-5-1"` écrit dans un job
  # survivrait à un changement de modèle sans que personne ne le voie.
  def self.model_for(task)
    return MODELS[:default] if task.nil?

    MODELS[task.to_sym] || raise(ArgumentError, "tâche Nova inconnue : #{task.inspect} " \
                                                "(connues : #{MODELS.keys.join(', ')})")
  end

  # Le plafond demandé, borné. Nul = celui de la conversation.
  def self.tokens_plafond(max_tokens)
    return MAX_TOKENS if max_tokens.nil?

    [ max_tokens.to_i, MAX_TOKENS_CEILING ].min
  end

  # ISC-1166 — UN REFUS N'EST PAS UNE PANNE. Le modèle a décidé de ne pas
  # répondre ; le rejouer à l'identique redonnerait le même refus. On rejoue donc
  # UNE fois avec le modèle par défaut — la famille change, le jugement aussi —
  # et si celui-là refuse également, on lève : à ce stade, ce n'est plus un aléa,
  # c'est la demande qui pose problème, et l'appelant doit l'apprendre.
  def self.rejouer_apres_refus(key, body, data, usage, read_timeout)
    accumulate_usage(usage, data["usage"]) if usage
    template = body[:model]
    Rails.logger.warn("[NovaBrain] refus du modèle #{template} — on rejoue avec #{MODELS[:default]}")
    raise Refused, "refus de #{template} (aucun repli possible)" if template == MODELS[:default]

    second = post(key, body.merge(model: MODELS[:default]), read_timeout: read_timeout)
    return second unless second["stop_reason"] == "refusal"

    accumulate_usage(usage, second["usage"]) if usage
    raise Refused, "refus de #{template} puis de #{MODELS[:default]}"
  end

  # ISC-622 — le préfixe de la requête (outils → système) ne bouge pas d'un tour
  # à l'autre : on le met en cache éphémère (5 minutes, aucun en-tête beta) en
  # marquant le DERNIER bloc système. L'ordre de mise en cache côté API embarque
  # les définitions d'outils dans le même préfixe — un seul point de coupe suffit.
  # Rien n'est marqué sur les messages : ils grossissent à chaque tour, et un
  # point de coupe mobile invaliderait le cache à chaque fois.
  # En dessous de 1 024 tokens l'API ignore simplement la demande — ce n'est pas
  # une erreur, et rien ici n'essaie de deviner la taille du prompt.
  def self.system_blocks(system)
    blocks = Array(system).map { |part| part.is_a?(Hash) ? part.dup : { type: "text", text: part.to_s } }
    return blocks if blocks.empty?

    blocks[-1] = blocks[-1].merge(cache_control: { type: "ephemeral" })
    blocks
  end

  def self.new_usage
    { input_tokens: 0, output_tokens: 0,
      cache_creation_input_tokens: 0, cache_read_input_tokens: 0,
      web_search_requests: 0, turns: 0 }
  end

  # Sum the native Claude `usage` of one turn into the accumulator (ISC-105).
  # ISC-624 — les recherches web sont comptées à part des tokens : Anthropic les
  # facture par requête (`usage.server_tool_use.web_search_requests`). La lecture
  # de page (`web_fetch`) n'a pas de surcoût — seuls ses tokens comptent — donc
  # rien à accumuler pour elle.
  def self.accumulate_usage(acc, u)
    acc[:turns] += 1
    return unless u
    acc[:input_tokens]                += u["input_tokens"].to_i
    acc[:output_tokens]               += u["output_tokens"].to_i
    acc[:cache_creation_input_tokens] += u["cache_creation_input_tokens"].to_i
    acc[:cache_read_input_tokens]     += u["cache_read_input_tokens"].to_i
    acc[:web_search_requests]         += u.dig("server_tool_use", "web_search_requests").to_i
  end

  # Persist one usage event (ISC-105→107). Best-effort: any failure (incl. an
  # absent `usage` ⇒ all-zero tokens) is swallowed so Nova always answers (ISC-116).
  # ISC-1181 (#1186) — `task` dit POURQUOI l'appel a eu lieu (`drafting`,
  # `delivery`, `relay`). Trois tâches partagent le même modèle depuis B6 : sans
  # elle, une facture qui triple ne dit pas laquelle a triplé. Nulle par défaut —
  # un appel de conversation n'a pas de tâche, et lui en inventer une fausserait
  # les totaux.
  def self.record_usage(usage, hub:, project:, ping_conversation:, triggered_by:, model: MODEL, task: nil)
    return unless hub && usage
    return if usage[:input_tokens].to_i.zero? && usage[:output_tokens].to_i.zero?

    NovaUsageEvent.create!(
      hub: hub, project: project, ping_conversation: ping_conversation, user: triggered_by,
      model: model, task: task.presence,
      input_tokens: usage[:input_tokens], output_tokens: usage[:output_tokens],
      cache_creation_input_tokens: usage[:cache_creation_input_tokens],
      cache_read_input_tokens: usage[:cache_read_input_tokens],
      web_search_requests: usage[:web_search_requests].to_i,
      turns: usage[:turns],
      cost_usd: NovaPricing.cost_usd(model: model, **usage.slice(
        :input_tokens, :output_tokens, :cache_creation_input_tokens, :cache_read_input_tokens,
        :web_search_requests))
    )
  rescue => e
    Rails.logger.warn("[NovaUsage] capture échouée : #{e.class} #{e.message}")
    nil
  end

  # #840 — un timeout ne perd plus la demande : on rejoue une fois. Seules les
  # pannes passagères sont rejouées ; une requête refusée (400/401) repart telle
  # quelle vers le message d'échec.
  def self.post(key, body, read_timeout: nil)
    attempt = 0
    begin
      attempt += 1
      request(key, body, read_timeout: read_timeout)
    rescue => e
      raise unless transient?(e) && attempt < MAX_ATTEMPTS

      Rails.logger.warn("[NovaBrain] appel Anthropic en échec passager " \
                        "(tentative #{attempt}/#{MAX_ATTEMPTS}) : #{e.class} #{e.message} — on rejoue")
      pause_before_retry(attempt)
      retry
    end
  end

  def self.pause_before_retry(attempt) = sleep(RETRY_DELAY * attempt)

  def self.request(key, body, read_timeout: nil)
    uri = URI(API_URL)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    http.open_timeout = OPEN_TIMEOUT
    http.write_timeout = WRITE_TIMEOUT
    # ISC-1166 — le délai de lecture est celui de la TÂCHE quand elle en demande
    # un (600 s pour la rédaction), celui dérivé de `MAX_TOKENS` sinon.
    http.read_timeout = read_timeout&.to_i || READ_TIMEOUT
    req = Net::HTTP::Post.new(uri)
    req["x-api-key"] = key
    req["anthropic-version"] = "2023-06-01"
    req["content-type"] = "application/json"
    req.body = body.to_json
    response = http.request(req)
    raise ApiError.new(response.code, error_detail(response)) unless response.is_a?(Net::HTTPSuccess)

    JSON.parse(response.body)
  end

  def self.error_detail(response)
    JSON.parse(response.body.to_s).dig("error", "message").presence || response.message
  rescue
    response.message
  end
end
