require "test_helper"

# ISC-1347 (#1274) — LE LINT DES GLYPHES : aucun repli silencieux.
#
# Le piège a déjà été payé une fois sur ce projet : `SearchHelper::RECORDABLE_ICON`
# faisait tomber cinq types sur `external_link` sans que personne le voie, parce
# qu'un repli muet ne rougit jamais. La table kind → glyphe de
# `NotificationsHelper` est donc TENUE PAR UNE MESURE : on relève ce qui existe
# vraiment — les kinds passés à `notify!` dans `app/`, ceux créés directement en
# `Notification.create!`, et toutes les clés `notifications.kinds.*` — et on exige
# qu'aucun ne manque.
#
# Le test mord dans les DEUX sens. Un kind neuf sans glyphe fait rougir la
# première assertion ; une entrée de table qui ne correspond plus à rien fait
# rougir la seconde, pour qu'une table morte ne se transmette pas de copie en
# copie comme une vérité.
class NotificationGlyphLintTest < ActiveSupport::TestCase
  include NotificationsHelper

  APP = Rails.root.join("app")

  # Les kinds écrits en clair dans le code : `notify!(kind: "…")`,
  # `Notification.create!(… kind: "…")`, et les tables qui en portent
  # (`CONTAINER_NOTIFICATIONS`, les appels `notify_post(… kind: "…")`).
  def self.kinds_du_code
    sources = Dir[APP.join("**/*.rb")].map { |f| File.read(f) }.join("\n")
    directs = sources.scan(/kind:\s*"([a-z_]+)"/).flatten
    # Les kinds CONSTRUITS : `"upload_transcript_#{issue}"` et ses trois issues,
    # `"transcript_#{…}"` de même. On les relève par leurs clés i18n plutôt que
    # de deviner l'interpolation — c'est la seconde source, ci-dessous, qui les
    # apporte. Ici on ne garde que ce qui est écrit noir sur blanc.
    directs.uniq.sort
  end

  def self.kinds_i18n
    I18n.t("notifications.kinds", locale: :fr).keys.map(&:to_s).sort
  end

  test "chaque kind vivant a un glyphe et une famille" do
    vivants = (self.class.kinds_du_code | self.class.kinds_i18n).sort
    # Les `kind:` du code ne sont pas tous des kinds de NOTIFICATION : d'autres
    # modèles ont une colonne `kind` (projets, outils, brouillons…). On ne
    # retient donc que ceux qui sont adressés à une notification — ceux que
    # l'i18n des notifications nomme, plus ceux qu'un `notify!` littéral passe.
    notifiants = vivants & (self.class.kinds_i18n | kinds_de_notify)

    orphelins = notifiants.reject { |kind| NotificationsHelper::GLYPHES.key?(kind) }
    assert_empty orphelins, <<~MSG
      #{orphelins.size} kind(s) de notification sans glyphe : #{orphelins.join(', ')}.
      Remède : une entrée dans `NotificationsHelper::GLYPHES` (famille + jeu + nom),
      et le libellé FR correspondant dans `notifications.kinds.*`. Pas de repli
      silencieux — c'est exactement ce qui a fait tomber cinq types de la
      recherche sur `external_link` sans que personne le voie.
    MSG
  end

  test "aucune entrée de la table ne désigne un kind mort" do
    vivants = (self.class.kinds_du_code | self.class.kinds_i18n)
    fantomes = NotificationsHelper::GLYPHES.keys - vivants

    assert_empty fantomes, <<~MSG
      #{fantomes.size} entrée(s) de `GLYPHES` ne correspondent à aucun kind émis
      ni à aucune clé `notifications.kinds.*` : #{fantomes.join(', ')}.
      Une table qui porte des morts se recopie comme une vérité.
    MSG
  end

  test "chaque kind de la table a un libellé français, jamais le repli humanize" do
    sans_libelle = NotificationsHelper::GLYPHES.keys.reject do |kind|
      I18n.exists?("notifications.kinds.#{kind}", :fr)
    end

    assert_empty sans_libelle, <<~MSG
      #{sans_libelle.size} kind(s) sans clé `notifications.kinds.*` : #{sans_libelle.join(', ')}.
      Sans elle, la ligne tombe sur `humanize` et rend de l'ANGLAIS
      (« Cloud link », « Hill chart ») au milieu d'une interface française.
    MSG
  end

  # Toute famille nommée par la table a sa teinte ET son libellé : une famille
  # sans teinte rendrait une tuile grise, une famille sans libellé une infobulle
  # vide pour qui ne voit pas la couleur.
  test "chaque famille a une teinte et un nom" do
    familles = NotificationsHelper::GLYPHES.values.map(&:first).uniq

    familles.each do |famille|
      assert NotificationsHelper::FAMILLES.key?(famille),
        "la famille « #{famille} » n'a pas de teinte dans `FAMILLES`"
      assert I18n.exists?("notifications.familles.#{famille}", :fr),
        "la famille « #{famille} » n'a pas de libellé `notifications.familles.#{famille}`"
    end
    assert_empty NotificationsHelper::FAMILLES.keys - familles,
      "une famille porte une teinte sans qu'aucun kind ne l'utilise"
  end

  # Le glyphe désigné existe VRAIMENT dans le jeu qu'il nomme. Sans ça,
  # `nav_icon` retombe sur son `record` générique — un repli muet de plus.
  test "chaque glyphe désigné existe dans son jeu d'icônes" do
    manquants = NotificationsHelper::GLYPHES.filter_map do |kind, (_famille, jeu, nom)|
      table = case jeu
      when :dash  then DashboardHelper::DASH_ICONS
      when :notif then NotificationsHelper::NOTIF_ICONS
      else ApplicationHelper::NAV_ICONS
      end
      "#{kind} → #{jeu}:#{nom}" unless table.key?(nom)
    end

    assert_empty manquants, <<~MSG
      #{manquants.size} glyphe(s) désignés n'existent pas : #{manquants.join(', ')}.
      `nav_icon` / `dash_icon` retomberaient sur leur icône générique sans rien dire.
    MSG
  end

  private

  # Les kinds passés à `notify!` en clair — la seule source qui prouve qu'un kind
  # est bien celui d'une NOTIFICATION et non la colonne `kind` d'un autre modèle.
  def kinds_de_notify
    sources = Dir[APP.join("**/*.rb")].map { |f| File.read(f) }.join("\n")
    (sources.scan(/notify!\([^)]*kind:\s*"([a-z_]+)"/m).flatten +
     sources.scan(/Notification\.create!\([^)]*kind:\s*"([a-z_]+)"/m).flatten).uniq
  end
end
