# ISC-1173→1181 (#1186) — LE DÉCOR DE LA BOUCLE GITHUB, SANS RÉSEAU.
#
# L'epic l'exige noir sur blanc : « Nova et GitHub se testent avec des clients
# bouchonnés ». Ce module donne les deux bouchons et le décor minimal d'une
# demande, pour que chaque banc de la tranche parte du même endroit — et pour
# qu'aucun d'eux ne soit tenté d'ouvrir un socket.
#
# `FauxGithub` ENREGISTRE ce qu'on lui demande (`appels`) : c'est ainsi qu'un
# test affirme « l'étiquette `agent:ready` a bien été posée » plutôt que
# « le job n'a pas levé ».
module BuilderGithubTestHelper
  # Un client GitHub qui ne parle à personne. Les réponses sont fournies à la
  # construction ; tout ce qui n'est pas fourni a un défaut inoffensif.
  class FauxGithub
    attr_reader :appels
    attr_accessor :issue_state, :labels, :issue_comments_list, :pulls, :compare_status

    def initialize(contents: {}, tree: [], search: [], issue_number: 4242,
                   issue_state: "open", labels: [], pulls: [], compare_status: nil,
                   issue_comments: [], erreur_contents: false)
      @contents = contents
      @tree = tree
      @search = search
      @issue_number = issue_number
      @issue_state = issue_state
      @labels = labels
      @pulls = pulls
      @compare_status = compare_status
      @issue_comments_list = issue_comments
      @erreur_contents = erreur_contents
      @appels = []
    end

    def repo = "semisto-org/terranova-2026"
    def configured? = true

    def create_issue(title:, body:, labels: [])
      @appels << { methode: :create_issue, title: title, body: body, labels: labels }
      { "number" => @issue_number, "html_url" => "https://github.com/#{repo}/issues/#{@issue_number}" }
    end

    def issue(number)
      @appels << { methode: :issue, number: number }
      { "number" => number, "state" => issue_state,
        "labels" => labels.map { |l| { "name" => l } } }
    end

    def issue_comments(number, since: nil)
      @appels << { methode: :issue_comments, number: number, since: since }
      issue_comments_list
    end

    def comment_issue(number, body)
      @appels << { methode: :comment_issue, number: number, body: body }
      { "id" => 1 }
    end

    def add_labels(number, labels)
      @appels << { methode: :add_labels, number: number, labels: Array(labels) }
      []
    end

    def remove_label(number, label)
      @appels << { methode: :remove_label, number: number, label: label }
      true
    end

    def reopen_issue(number)
      @appels << { methode: :reopen_issue, number: number }
      { "number" => number, "state" => "open" }
    end

    def pulls_for_issue(number)
      @appels << { methode: :pulls_for_issue, number: number }
      pulls
    end

    def pull(number)
      @appels << { methode: :pull, number: number }
      pulls.find { |pr| pr[:number] == number.to_i }
    end

    def compare(base, head)
      @appels << { methode: :compare, base: base, head: head }
      compare_status
    end

    def contents(path, ref: nil)
      @appels << { methode: :contents, path: path, ref: ref }
      raise GithubClient::Error.new("GitHub 500", status: 500) if @erreur_contents

      corps = @contents[path]
      corps.nil? ? nil : { path: path, name: File.basename(path), size: corps.bytesize, content: corps }
    end

    def search_code(query)
      @appels << { methode: :search_code, query: query }
      @search
    end

    def tree(path = "", ref: nil)
      @appels << { methode: :tree, path: path, ref: ref }
      @tree
    end

    # Ce qui a été demandé d'un certain genre — la question que posent les tests.
    def appels_de(methode) = appels.select { |a| a[:methode] == methode }
    def etiquettes_posees = appels_de(:add_labels).flat_map { |a| a[:labels] }
  end

  def faux_github(**options) = FauxGithub.new(**options)

  # Remplace `NovaBrain.respond` pour la durée du bloc (même patron qu'en B5).
  # `captures` recueille les arguments reçus : c'est ainsi qu'on affirme ce qui
  # est PARTI au modèle, et non seulement ce qui en est revenu.
  def with_nova(reponses, captures = [])
    file = Array(reponses).dup
    original = NovaBrain.method(:respond)
    NovaBrain.define_singleton_method(:respond) do |**kwargs|
      captures << kwargs
      suite = file.shift || "…"
      suite.respond_to?(:call) ? suite.call(kwargs) : suite
    end
    yield
  ensure
    NovaBrain.define_singleton_method(:respond, original)
  end

  # Remplace `GithubClient.new` pour la durée du bloc : c'est ce qui rend les
  # JOBS bouchonnables sans leur ajouter un paramètre qui n'existerait que pour
  # le banc.
  def with_github(faux)
    original = GithubClient.method(:new)
    GithubClient.define_singleton_method(:new) { |**| faux }
    yield
  ensure
    GithubClient.define_singleton_method(:new, original)
  end

  # Pose `BUILDER_GITHUB_TOKEN` (et le dépôt) le temps du bloc — sans quoi
  # `GithubClient.configured?`, que la sync interroge avant tout, dirait non.
  def avec_github_configure(token: "jeton-de-banc", repo: "semisto-org/terranova-2026")
    anciens = ENV.slice("BUILDER_GITHUB_TOKEN", "BUILDER_GITHUB_REPO")
    ENV["BUILDER_GITHUB_TOKEN"] = token
    ENV["BUILDER_GITHUB_REPO"] = repo
    yield
  ensure
    %w[BUILDER_GITHUB_TOKEN BUILDER_GITHUB_REPO].each do |cle|
      anciens[cle].nil? ? ENV.delete(cle) : ENV[cle] = anciens[cle]
    end
  end

  # `SOURCE_COMMIT` est NUL en local et en test, et c'est attendu : Coolify
  # l'injecte au conteneur. Les bancs qui parlent de livraison doivent donc le
  # poser eux-mêmes, et c'est très bien ainsi — le défaut du doute est le
  # silence.
  def avec_revision(sha)
    ancien = ENV["SOURCE_COMMIT"]
    sha.nil? ? ENV.delete("SOURCE_COMMIT") : ENV["SOURCE_COMMIT"] = sha
    yield
  ensure
    ancien.nil? ? ENV.delete("SOURCE_COMMIT") : ENV["SOURCE_COMMIT"] = ancien
  end

  # ── Le décor ───────────────────────────────────────────────────────────────

  def batisseur
    @batisseur ||= begin
      user = users(:two)
      InterfaceGrant.find_or_create_by!(user: user, interface: "builder", hub_id: nil)
      user.reload
    end
  end

  def demande_simple(titre: "Le calendrier saute une semaine", corps: "Je ne vois pas la semaine 34.",
                     kind: "bug", status: nil, creator: nil, **attrs)
    demande = BuilderRequest.new(kind: kind, **attrs)
    demande.importing = true # pas d'accusé de réception : ce n'est pas le sujet ici
    recording = Recording.compose!(bucket: Project.builder, creator: creator || users(:one),
                                   recordable: demande, title: titre)
    demande.update!(body: "<div>#{corps}</div>", triaged_at: Time.current)
    demande.update_column(:status, status) if status
    recording.reload
  end

  # Une PR normalisée, telle que `GithubClient#pull` la rend.
  def faux_pr(number: 99, state: "closed", merged: true, sha: "abc123", body: "", title: "Une PR")
    { number: number, state: state, merged: merged,
      merged_at: merged ? "2026-09-16T10:00:00Z" : nil,
      merge_commit_sha: sha, title: title, body: body,
      html_url: "https://github.com/semisto-org/terranova-2026/pull/#{number}" }
  end
end
