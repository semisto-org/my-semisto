require "test_helper"

# ISC-1173 (#1186) — LE CLIENT GITHUB, SANS QU'UN PAQUET NE PARTE.
#
# `transport` est le SEUL point réseau de la classe : on le remplace, et tout le
# reste — typage des erreurs, décodage base64, extraction des PR d'une issue,
# absence du jeton dans les messages — se mesure pour de vrai.
class GithubClientTest < ActiveSupport::TestCase
  JETON = "github_pat_SECRET_A_NE_JAMAIS_ECRIRE".freeze

  def client(reponses)
    c = GithubClient.new(repo: "semisto-org/terranova-2026", token: JETON)
    appels = []
    c.define_singleton_method(:transport) do |method, url, body|
      appels << { method: method, url: url, body: body }
      suite = reponses.respond_to?(:call) ? reponses.call(method, url, body) : reponses.shift
      suite || [ 200, "{}" ]
    end
    c.define_singleton_method(:appels) { appels }
    c
  end

  def json(hash) = [ 200, hash.to_json ]

  # ── La configuration ───────────────────────────────────────────────────────

  test "le dépôt par défaut est celui du projet, l'environnement prime" do
    ancien = ENV["BUILDER_GITHUB_REPO"]
    ENV.delete("BUILDER_GITHUB_REPO")
    assert_equal GithubClient::DEFAULT_REPO, GithubClient.repo
    ENV["BUILDER_GITHUB_REPO"] = "autre/depot"
    assert_equal "autre/depot", GithubClient.repo
  ensure
    ancien.nil? ? ENV.delete("BUILDER_GITHUB_REPO") : ENV["BUILDER_GITHUB_REPO"] = ancien
  end

  # ISC-1173 — NON CONFIGURÉ N'EST PAS UNE PANNE : chaque méthode lève
  # `NotConfigured`, et `NotConfigured` n'est PAS une `Error` (sans quoi le
  # `retry_on` des jobs rejouerait trois fois une variable absente).
  test "sans jeton, chaque méthode lève NotConfigured — et ce n'est pas une Error" do
    nu = GithubClient.new(repo: "semisto-org/terranova-2026", token: nil)
    refute nu.configured?
    refute GithubClient::NotConfigured <= GithubClient::Error

    assert_raises(GithubClient::NotConfigured) { nu.create_issue(title: "x", body: "y", labels: []) }
    assert_raises(GithubClient::NotConfigured) { nu.issue(1) }
    assert_raises(GithubClient::NotConfigured) { nu.issue_comments(1) }
    assert_raises(GithubClient::NotConfigured) { nu.comment_issue(1, "x") }
    assert_raises(GithubClient::NotConfigured) { nu.add_labels(1, [ "a" ]) }
    assert_raises(GithubClient::NotConfigured) { nu.remove_label(1, "a") }
    assert_raises(GithubClient::NotConfigured) { nu.reopen_issue(1) }
    assert_raises(GithubClient::NotConfigured) { nu.pull(1) }
    assert_raises(GithubClient::NotConfigured) { nu.pulls_for_issue(1) }
    assert_raises(GithubClient::NotConfigured) { nu.compare("a", "b") }
    assert_raises(GithubClient::NotConfigured) { nu.contents("CLAUDE.md") }
    assert_raises(GithubClient::NotConfigured) { nu.search_code("x") }
    assert_raises(GithubClient::NotConfigured) { nu.tree("app") }
  end

  # ── Les issues ─────────────────────────────────────────────────────────────

  test "create_issue poste titre, corps et étiquettes" do
    c = client([ json({ "number" => 42, "html_url" => "https://github.com/x/y/issues/42" }) ])
    issue = c.create_issue(title: "Un titre", body: "Un corps", labels: %w[source:builder agent:ready])

    assert_equal 42, issue["number"]
    envoi = JSON.parse(c.appels.first[:body])
    assert_equal "Un titre", envoi["title"]
    assert_equal %w[source:builder agent:ready], envoi["labels"]
    assert_equal :post, c.appels.first[:method]
    assert_includes c.appels.first[:url], "/repos/semisto-org/terranova-2026/issues"
  end

  test "issue, issue_comments avec since, comment_issue et add_labels" do
    c = client(->(method, url, _b) do
      next json({ "number" => 7, "state" => "open" }) if method == :get && url.end_with?("/issues/7")
      next json([ { "id" => 1, "body" => "coucou" } ]) if url.include?("/issues/7/comments") && method == :get
      json({})
    end)

    assert_equal "open", c.issue(7)["state"]
    commentaires = c.issue_comments(7, since: Time.utc(2026, 9, 1))
    assert_equal 1, commentaires.length
    assert_includes c.appels.last[:url], "since=2026-09-01T00%3A00%3A00Z"

    c.comment_issue(7, "bonjour")
    assert_equal "bonjour", JSON.parse(c.appels.last[:body])["body"]

    c.add_labels(7, [ "agent:ready" ])
    assert_equal [ "agent:ready" ], JSON.parse(c.appels.last[:body])["labels"]
  end

  # ISC-1178 — retirer une étiquette ABSENTE est un succès : le geste voulu
  # (« qu'elle ne soit plus là ») est déjà obtenu, et c'est ce qui rend la
  # réouverture idempotente sans connaître les codes HTTP de GitHub.
  test "remove_label rend false sur 404 et true sinon" do
    assert_equal true, client([ [ 200, "[]" ] ]).remove_label(7, "agent:done")
    assert_equal false, client([ [ 404, '{"message":"Label does not exist"}' ] ]).remove_label(7, "agent:done")
  end

  test "reopen_issue passe l'état à open" do
    c = client([ json({ "number" => 7, "state" => "open" }) ])
    c.reopen_issue(7)
    assert_equal :patch, c.appels.first[:method]
    assert_equal "open", JSON.parse(c.appels.first[:body])["state"]
  end

  # ── Les PR ─────────────────────────────────────────────────────────────────

  test "pulls_for_issue lit la TIMELINE et normalise chaque PR" do
    c = client(->(_m, url, _b) do
      next json([ { "event" => "labeled" },
                  { "event" => "cross-referenced",
                    "source" => { "issue" => { "number" => 99, "pull_request" => { "url" => "…" } } } },
                  { "event" => "cross-referenced", "source" => { "issue" => { "number" => 3 } } } ]) if url.include?("/timeline")
      next json({ "number" => 99, "state" => "closed", "merged_at" => "2026-09-16T10:00:00Z",
                  "merge_commit_sha" => "abc123", "title" => "T", "body" => "B" }) if url.include?("/pulls/99")
      json({})
    end)

    prs = c.pulls_for_issue(7)
    assert_equal 1, prs.length, "l'issue croisée SANS pull_request n'est pas une PR"
    assert_equal 99, prs.first[:number]
    assert_equal "abc123", prs.first[:merge_commit_sha]
    assert prs.first[:merged]
  end

  test "pulls_for_issue retombe sur la RECHERCHE quand la timeline est vide" do
    c = client(->(_m, url, _b) do
      next json([]) if url.include?("/timeline")
      next json({ "items" => [ { "number" => 12 } ] }) if url.include?("/search/issues")
      next json({ "number" => 12, "state" => "open", "merged_at" => nil }) if url.include?("/pulls/12")
      json({})
    end)

    prs = c.pulls_for_issue(7)
    assert_equal [ 12 ], prs.map { |pr| pr[:number] }
    refute prs.first[:merged]
  end

  test "compare rend le statut, et nil quand GitHub ne connaît pas la révision" do
    assert_equal "ahead", client([ json({ "status" => "ahead" }) ]).compare("abc", "def")
    assert_nil client([ [ 404, '{"message":"Not Found"}' ] ]).compare("abc", "def")
    assert_nil client([]).compare("abc", nil)
  end

  # ── La lecture du dépôt ────────────────────────────────────────────────────

  test "contents décode le base64 et rend une chaîne binaire" do
    octets = "\x89PNG\r\n\x1A\n".dup.force_encoding(Encoding::BINARY)
    c = client([ json({ "path" => "screenshots/a.png", "name" => "a.png", "size" => 8,
                        "encoding" => "base64", "content" => Base64.encode64(octets) }) ])
    fichier = c.contents("screenshots/a.png", ref: "agent-screenshots")

    assert_equal octets, fichier[:content]
    assert_equal "a.png", fichier[:name]
    assert_includes c.appels.first[:url], "ref=agent-screenshots"
  end

  test "contents rend nil sur 404 — un fichier absent est une réponse, pas une panne" do
    assert_nil client([ [ 404, '{"message":"Not Found"}' ] ]).contents("nexiste.pas")
  end

  test "search_code borne la requête au dépôt et rend des chemins" do
    c = client([ json({ "items" => [ { "path" => "app/models/x.rb", "name" => "x.rb" } ] }) ])
    resultats = c.search_code("BuilderRequest")

    assert_equal [ "app/models/x.rb" ], resultats.map { |r| r[:path] }
    assert_includes c.appels.first[:url], "repo%3Asemisto-org%2Fterranova-2026"
  end

  test "tree liste un répertoire" do
    c = client([ json([ { "path" => "app/models/a.rb", "type" => "file", "size" => 10 },
                        { "path" => "app/models/sous", "type" => "dir", "size" => 0 } ]) ])
    assert_equal %w[file dir], c.tree("app/models").map { |e| e[:type] }
  end

  # ── Les erreurs ────────────────────────────────────────────────────────────

  test "un 5xx est TRANSITOIRE, un 4xx ne l'est pas" do
    transitoire = assert_raises(GithubClient::TransientError) { client([ [ 503, "{}" ] ]).issue(1) }
    assert_equal 503, transitoire.status

    definitive = assert_raises(GithubClient::Error) { client([ [ 422, '{"message":"Validation failed"}' ] ]).issue(1) }
    assert_equal 422, definitive.status
    refute_kind_of GithubClient::TransientError, definitive
    assert_includes definitive.message, "Validation failed"
  end

  test "une panne de socket devient une TransientError" do
    c = GithubClient.new(repo: "o/r", token: JETON)
    c.define_singleton_method(:transport) { |*| raise Net::ReadTimeout }
    assert_raises(GithubClient::TransientError) { c.issue(1) }
  end

  # ISC-1181 — AUCUN SECRET DANS LES MESSAGES. Un jeton qui fuit dans Sentry ou
  # dans une note interne ne se rattrape pas : on le révoque, et on recommence.
  test "le jeton n'apparaît dans AUCUN message d'erreur" do
    [ [ 401, %({"message":"Bad credentials for #{JETON}"}) ], [ 503, "{}" ] ].each do |reponse|
      erreur = assert_raises(GithubClient::Error) { client([ reponse ]).issue(1) }
      refute_includes erreur.message, JETON
    end

    c = GithubClient.new(repo: "o/r", token: JETON)
    c.define_singleton_method(:transport) { |*| raise SocketError, "getaddrinfo" }
    reseau = assert_raises(GithubClient::TransientError) { c.issue(1) }
    refute_includes reseau.message, JETON
  end
end
