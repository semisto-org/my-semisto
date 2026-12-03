require "net/http"
require "json"
require "base64"

# ISC-1173 (#1186) — LE CLIENT GITHUB DU BUILDER.
#
# La boucle de fabrication (Planifié → issue rédigée → En cours → Livré) parle à
# GitHub, et GitHub est la seule dépendance externe du Builder qui puisse écrire
# quelque part qu'on ne contrôle pas. D'où les trois règles tenues ici :
#
#   1. LA CONFIGURATION VIT DANS L'ENVIRONNEMENT, jamais en base. Un jeton
#      fine-grained en base serait lisible par toute personne qui atteint une
#      console, et voyagerait dans les sauvegardes. `BUILDER_GITHUB_REPO` et
#      `BUILDER_GITHUB_TOKEN` sont lus À CHAQUE APPEL (et non figés au boot) :
#      c'est ce qui permet à la suite de les poser et de les retirer sans
#      redémarrer, et à Coolify de les changer sans reconstruire l'image.
#   2. NON CONFIGURÉ N'EST PAS UNE PANNE. Sans jeton, chaque méthode lève
#      `NotConfigured` — les jobs l'attrapent, journalisent une ligne et
#      s'arrêtent là. Un développement local sans jeton doit continuer de
#      tourner : c'est le cas le plus fréquent, pas le cas d'exception.
#   3. LE JETON N'APPARAÎT NULLE PART. Ni dans un message d'erreur, ni dans une
#      URL, ni dans un journal. Il ne voyage que dans l'en-tête `Authorization`.
#      Un test l'affirme, parce qu'un secret qui fuit dans Sentry ne se rattrape
#      pas.
#
# LE SEUL POINT RÉSEAU est `transport` : c'est lui que la suite bouchonne, et
# c'est pourquoi tout le reste (typage des erreurs, décodage base64, extraction
# des PR d'une issue) se teste sans qu'un paquet ne parte.
class GithubClient
  API_HOST = "https://api.github.com".freeze
  DEFAULT_REPO = "semisto-org/terranova-2026".freeze
  # Distinct de `Terranova-Nova` (NovaSkills) À DESSEIN : les deux appellent
  # GitHub pour des raisons différentes, avec des jetons différents, et un
  # quota dépassé doit pouvoir se lire dans les journaux de GitHub sans avoir
  # à deviner lequel des deux l'a mangé.
  USER_AGENT = "Terranova-Builder".freeze
  ACCEPT = "application/vnd.github+json".freeze
  API_VERSION = "2022-11-28".freeze

  OPEN_TIMEOUT = 5
  READ_TIMEOUT = 30

  # Une erreur d'API GitHub, avec SON statut. Le statut est ce qui décide si l'on
  # rejoue ou non (ISC-1181) : un 422 rejoué trois fois reste un 422.
  class Error < StandardError
    attr_reader :status

    def initialize(message, status: nil)
      @status = status&.to_i
      super(message)
    end
  end

  # 5xx, 429 et les pannes de socket : la même requête, refaite dans une minute,
  # a de bonnes chances de passer. C'est la SEULE famille que les jobs rejouent.
  class TransientError < Error; end

  # Ni jeton, ni dépôt : il n'y a rien à tenter. Volontairement HORS de `Error`,
  # pour qu'un `retry_on` ne puisse jamais rejouer trois fois une absence de
  # configuration.
  NotConfigured = Class.new(StandardError)

  RETRYABLE_STATUSES = [ 408, 429, 500, 502, 503, 504 ].freeze

  NETWORK_ERRORS = [
    Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout,
    Errno::ECONNRESET, Errno::ECONNABORTED, Errno::EPIPE, Errno::ETIMEDOUT,
    EOFError, SocketError, OpenSSL::SSL::SSLError, IOError
  ].freeze

  class << self
    def repo = ENV["BUILDER_GITHUB_REPO"].presence || DEFAULT_REPO
    def token = ENV["BUILDER_GITHUB_TOKEN"].presence
    def configured? = token.present?
  end

  def initialize(repo: self.class.repo, token: self.class.token)
    @repo = repo.presence
    @token = token.presence
  end

  attr_reader :repo

  def configured? = @token.present? && @repo.present?

  # ── LES ISSUES ──────────────────────────────────────────────────────────────

  def create_issue(title:, body:, labels: [])
    request(:post, "/repos/#{repo}/issues",
            body: { title: title, body: body, labels: Array(labels) })
  end

  def issue(number) = request(:get, "/repos/#{repo}/issues/#{number.to_i}")

  # `since` est la borne de GitHub elle-même (ISO8601) : filtrer côté serveur
  # évite de rapatrier deux ans de fil pour en garder trois lignes.
  def issue_comments(number, since: nil)
    Array(request(:get, "/repos/#{repo}/issues/#{number.to_i}/comments",
                  query: { since: since.respond_to?(:iso8601) ? since.iso8601 : since.presence }))
  end

  def comment_issue(number, body)
    request(:post, "/repos/#{repo}/issues/#{number.to_i}/comments", body: { body: body })
  end

  def add_labels(number, labels)
    etiquettes = Array(labels).map(&:to_s).reject(&:blank?)
    return [] if etiquettes.empty?

    request(:post, "/repos/#{repo}/issues/#{number.to_i}/labels", body: { labels: etiquettes })
  end

  # Retirer une étiquette ABSENTE n'est pas une erreur : GitHub répond 404, et
  # le geste voulu (« qu'elle ne soit plus là ») est déjà obtenu. Rendre `false`
  # plutôt que lever, c'est ce qui rend la réouverture idempotente sans que
  # l'appelant ait à connaître les codes HTTP de GitHub.
  def remove_label(number, label)
    request(:delete, "/repos/#{repo}/issues/#{number.to_i}/labels/#{ERB::Util.url_encode(label.to_s)}")
    true
  rescue Error => e
    raise unless e.status == 404

    false
  end

  def reopen_issue(number)
    request(:patch, "/repos/#{repo}/issues/#{number.to_i}", body: { state: "open" })
  end

  # ── LES PULL REQUESTS ───────────────────────────────────────────────────────

  # Les PR qui RÉFÉRENCENT cette issue. Deux chemins, dans cet ordre :
  #
  #   • la TIMELINE de l'issue (`cross-referenced`) — c'est la source exacte :
  #     elle porte ce que GitHub a lui-même relié, y compris les « Closes #n »
  #     du corps d'une PR ;
  #   • à défaut (timeline indisponible, jeton sans le droit), la RECHERCHE
  #     (`type:pr "#n"`), qui ratisse plus large et peut rendre un faux positif
  #     — d'où l'ordre, et non l'inverse.
  #
  # Rend des PR NORMALISÉES (cf. `pull`), pas des objets bruts : les deux
  # chemins ne rendent pas la même forme, et l'appelant ne doit pas avoir à le
  # savoir.
  def pulls_for_issue(number)
    numeros = numeros_par_timeline(number)
    numeros = numeros_par_recherche(number) if numeros.empty?
    numeros.uniq.filter_map { |n| pull(n) }
  end

  # La PR, réduite à ce dont la boucle a besoin. `merged_at` ET
  # `merge_commit_sha` : le premier dit QUE c'est fusionné, le second dit QUOI —
  # et c'est le second qui sert à savoir si la révision qui tourne le contient.
  def pull(number)
    brute = request(:get, "/repos/#{repo}/pulls/#{number.to_i}")
    return nil if brute.blank?

    normaliser_pull(brute)
  end

  # `identical | ahead | behind | diverged` — la réponse à « la révision qui
  # tourne contient-elle cette fusion ? ». `nil` quand GitHub ne connaît pas
  # l'une des deux révisions (404) : on ne DEVINE pas, et l'appelant préfère ne
  # rien annoncer plutôt qu'annoncer faux.
  def compare(base, head)
    return nil if base.blank? || head.blank?

    reponse = request(:get, "/repos/#{repo}/compare/#{ERB::Util.url_encode(base.to_s)}...#{ERB::Util.url_encode(head.to_s)}")
    reponse&.dig("status")
  rescue Error => e
    raise unless e.status == 404

    nil
  end

  # ── LA LECTURE DU DÉPÔT ─────────────────────────────────────────────────────

  # Le CONTENU d'un fichier, décodé. GitHub le rend en base64 ; le décodage vit
  # ici pour que personne n'ait à s'en souvenir — et le résultat est une chaîne
  # BINAIRE (`ASCII-8BIT`), parce que ce chemin sert aussi à rapatrier des PNG.
  # `nil` sur 404 : un fichier absent n'est pas une panne, c'est une réponse.
  def contents(path, ref: nil)
    brute = request(:get, "/repos/#{repo}/contents/#{chemin(path)}", query: { ref: ref.presence })
    return nil if brute.blank? || brute.is_a?(Array)

    { path: brute["path"], name: brute["name"], size: brute["size"].to_i,
      content: decoder(brute) }
  rescue Error => e
    raise unless e.status == 404

    nil
  end

  def search_code(query)
    reponse = request(:get, "/search/code", query: { q: "#{query} repo:#{repo}", per_page: 20 })
    Array(reponse&.dig("items")).map { |item| { path: item["path"], name: item["name"] } }
  rescue Error => e
    # La recherche de code de GitHub répond 403 quand elle est indisponible pour
    # le jeton et 422 sur une requête qu'elle ne sait pas analyser. Ni l'une ni
    # l'autre n'est une raison d'abandonner une rédaction : on rend une liste
    # vide, et le modèle continue avec ce qu'il sait.
    raise if e.status.nil? || e.status >= 500

    []
  end

  # Le LISTING d'un répertoire (l'API `contents` sur un dossier). Nommé `tree`
  # parce que c'est ce que le modèle en fait : regarder ce qu'il y a à cet
  # endroit avant de demander un fichier.
  def tree(path = "", ref: nil)
    brute = request(:get, "/repos/#{repo}/contents/#{chemin(path)}", query: { ref: ref.presence })
    Array(brute).map { |e| { path: e["path"], type: e["type"], size: e["size"].to_i } }
  rescue Error => e
    raise unless e.status == 404

    []
  end

  private

  def chemin(path) = path.to_s.delete_prefix("/").split("/").map { |s| ERB::Util.url_encode(s) }.join("/")

  def decoder(brute)
    return brute["content"].to_s if brute["encoding"] != "base64"

    Base64.decode64(brute["content"].to_s)
  end

  def normaliser_pull(brute)
    { number: brute["number"].to_i, state: brute["state"],
      merged_at: brute["merged_at"], merge_commit_sha: brute["merge_commit_sha"],
      merged: brute["merged_at"].present?,
      title: brute["title"].to_s, body: brute["body"].to_s,
      html_url: brute["html_url"].to_s }
  end

  def numeros_par_timeline(number)
    evenements = Array(request(:get, "/repos/#{repo}/issues/#{number.to_i}/timeline",
                               query: { per_page: 100 }))
    evenements.filter_map do |e|
      next unless e["event"] == "cross-referenced"

      source = e.dig("source", "issue")
      next unless source.is_a?(Hash) && source["pull_request"].present?

      source["number"].to_i
    end
  rescue Error
    []
  end

  def numeros_par_recherche(number)
    reponse = request(:get, "/search/issues",
                      query: { q: %(repo:#{repo} type:pr "##{number.to_i}"), per_page: 20 })
    Array(reponse&.dig("items")).map { |item| item["number"].to_i }
  rescue Error
    []
  end

  # ── LA REQUÊTE ──────────────────────────────────────────────────────────────

  def request(method, path, body: nil, query: nil)
    raise NotConfigured, "GitHub n'est pas configuré (BUILDER_GITHUB_TOKEN / BUILDER_GITHUB_REPO)" unless configured?

    url = API_HOST + path
    parametres = (query || {}).compact.reject { |_, v| v.respond_to?(:empty?) && v.empty? }
    url += "?#{URI.encode_www_form(parametres)}" if parametres.any?
    statut, corps = appeler(method, url, body)
    return parser(corps) if statut.between?(200, 299)

    raise erreur(statut, method, path, corps)
  end

  # La conversion « panne de socket → TransientError » vit ICI et non dans
  # `transport` : `transport` est le point qu'on remplace au banc, et une garde
  # posée dedans disparaîtrait avec lui. Elle doit valoir pour toute
  # implémentation du transport, y compris bouchonnée.
  def appeler(method, url, body)
    transport(method, url, body&.to_json)
  rescue *NETWORK_ERRORS => e
    raise TransientError.new(caviarder("GitHub injoignable (#{e.class} #{e.message})"))
  end

  # Le message d'une erreur ne porte QUE : le statut, le verbe, le chemin, et le
  # `message` que GitHub a rendu. Jamais le jeton, jamais les en-têtes, jamais
  # le corps complet (une réponse d'erreur peut citer la requête).
  def erreur(statut, method, path, corps)
    detail = begin
      JSON.parse(corps.to_s)["message"].to_s.presence
    rescue JSON::ParserError
      nil
    end
    message = "GitHub #{statut} sur #{method.to_s.upcase} #{path}#{detail ? " : #{detail}" : ""}"
    classe = RETRYABLE_STATUSES.include?(statut) ? TransientError : Error
    classe.new(caviarder(message), status: statut)
  end

  # La ceinture, par-dessus les bretelles. Le jeton ne voyage que dans
  # l'en-tête `Authorization` et GitHub ne le renvoie pas — mais ce message
  # finit dans Sentry ET dans les notes internes d'une demande, lisibles par
  # tous les bâtisseurs. Un secret qui fuit là ne se rattrape pas : on révoque
  # et on recommence. Le coût de cette ligne est nul ; celui de l'oublier ne
  # l'est pas.
  def caviarder(texte)
    return texte if @token.blank?

    texte.gsub(@token, "[jeton]")
  end

  def parser(corps)
    return nil if corps.blank?

    JSON.parse(corps)
  rescue JSON::ParserError
    nil
  end

  VERBES = { get: Net::HTTP::Get, post: Net::HTTP::Post,
             patch: Net::HTTP::Patch, delete: Net::HTTP::Delete }.freeze

  # LE SEUL POINT RÉSEAU de la classe — c'est lui que la suite bouchonne.
  # Rend `[statut, corps]` ; une panne de socket devient une `TransientError`
  # ICI, pour que `request` n'ait qu'un seul genre d'échec à traduire.
  def transport(method, url, body)
    uri = URI(url)
    req = VERBES.fetch(method).new(uri)
    req["Authorization"] = "Bearer #{@token}"
    req["User-Agent"] = USER_AGENT
    req["Accept"] = ACCEPT
    req["X-GitHub-Api-Version"] = API_VERSION
    if body
      req["Content-Type"] = "application/json"
      req.body = body
    end
    res = Net::HTTP.start(uri.host, uri.port, use_ssl: true,
                          open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) { |h| h.request(req) }
    [ res.code.to_i, res.body.to_s ]
  end
end
