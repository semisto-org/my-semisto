# Extracts @handles from a body and resolves them, within a single hub, to the
# set of users to mention/notify. A handle may be a person (@m.brasseur) or a Group
# (@cercle-design, ISC-46) which expands to all its members. Hub-scoped: only
# users who are members of this hub, and only this hub's groups, can be resolved.
class MentionParser
  # Unicode-aware so French group names (@équipe) tokenize too.
  TOKEN = /@([\p{L}\p{N}][\p{L}\p{N}._-]*)/u

  # `audience:` (bug Michael 2026-08-19) — la pièce du recording : les seuls
  # utilisateurs résolvables (membres d'un projet invite_only, hub entier en
  # all_access — `Project#mentionable_users`). Absente : tout le hub, le
  # contrat historique #109. L'expansion d'un groupe est bornée à la même
  # pièce : @cercle-design ne cite que ceux de ses membres qui peuvent VOIR.
  def initialize(hub:, text:, audience: nil)
    @hub = hub
    @text = text.to_s
    @audience = audience
  end

  # → Array<User> (deduped, bounded to the audience).
  def users
    return [] if keys.empty?

    (direct_users + group_users).uniq
  end

  # #798 — l'expansion des GROUPES seule. Le chat et les pings citent les
  # personnes par leur NOM (« @Marie Dupont », `MentionScan`) et non par un
  # handle : ils ont besoin de cette moitié-ci, pas de l'autre. L'extraire
  # plutôt que de la recopier — c'est la règle « un groupe cité ne cite que
  # ceux de ses membres qui peuvent VOIR », et elle ne doit exister qu'une fois.
  def group_users
    groups.flat_map(&:users).select { |u| audience_members.include?(u) }.uniq
  end

  # #798 — les GROUPES cités qui ont réellement une audience ici. Le surlignage
  # du chat en a besoin : le corps porte « @jardin-foret », qu'aucun nom de
  # personne ne matche, et une citation qui notifie sans se voir est une
  # citation qu'on croit avoir manquée.
  def groups
    return [] if keys.empty?

    members = audience_members
    @hub.groups.to_a
        .select { |g| keys.include?(g.handle) }
        .select { |g| g.users.any? { |u| members.include?(u) } }
  end

  private

  def direct_users = audience_members.select { |u| keys.include?(u.handle) }

  def audience_members
    @audience_members ||= (@audience || @hub.users).to_a
  end

  # Match both the raw lowercased form and the slug form, so @équipe == handle "equipe".
  def keys
    @keys ||= @text.scan(TOKEN).flatten.flat_map { |t| [ t.downcase, t.parameterize ] }.uniq
  end
end
