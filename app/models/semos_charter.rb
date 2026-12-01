require "digest"

# LA CHARTE DES SEMOS (epic #826, P54 ; chapitre 6 du guide, D32).
#
# Le texte stable vit en i18n (`config/locales/semos_charter.fr.yml`) ; les
# valeurs — crédit d'activation, fonte, plancher, étalement — viennent de la
# règle en vigueur (`SemosPolicy`). Changer une valeur de la règle met la charte
# à jour sans demander de nouvel accord ; changer le TEXTE, c'est une nouvelle
# version, que chacun doit ré-accepter (article 12).
#
# POUR CHANGER LE TEXTE DE LA CHARTE :
#   1. modifier le fichier de locale ;
#   2. si le fond change, monter `VERSION` : chaque détenteur de portefeuille
#      verra la nouvelle version à accepter dans My Semisto ;
#   3. consigner l'empreinte du nouveau texte dans `SOURCE_DIGESTS`, sous la
#      version en cours (le test `semos_charter_test` donne la valeur).
# Une retouche de pure forme (une coquille) peut garder la version : c'est
# alors une décision consciente, inscrite dans `SOURCE_DIGESTS`, pas un oubli.
class SemosCharter
  VERSION = 1

  # Date de chaque version : le journal du guide les affiche.
  PUBLISHED_ON = {
    1 => Date.new(2026, 10, 10) # relue et approuvée par Michael (« une bonne v1 »)
  }.freeze

  # Empreinte du texte source (gabarits i18n, avant valeurs) de chaque version.
  SOURCE_DIGESTS = {
    1 => "60214866035188f7e24dfbb21e4b3f9681ba1c11f58886119ce160a74e66e30a"
  }.freeze

  Article = Data.define(:number, :title, :body)

  def self.source_digest(locale: :fr)
    articles = I18n.t("semos.charter.articles", locale: locale)
    Digest::SHA256.hexdigest(JSON.generate(articles.map { |a| [ a[:title], a[:body] ] }))
  end

  attr_reader :policy, :version

  def initialize(policy, version: VERSION)
    @policy = policy
    @version = version
  end

  def title = I18n.t("semos.charter.title")

  def articles
    I18n.t("semos.charter.articles").each_with_index.map do |article, index|
      Article.new(number: index + 1, title: article[:title], body: format(article[:body]))
    end
  end

  # Le texte exact que la personne a sous les yeux : c'est lui que garde l'accord.
  def to_text
    lines = [ "#{title} — version #{version}", "" ]
    articles.each { |a| lines << "#{a.number}. #{a.title}. #{a.body}" }
    lines.join("\n")
  end

  def digest = Digest::SHA256.hexdigest(to_text)

  private

  def format(body)
    body % {
      initial_credit: Semos.amount(policy.initial_credit_cents),
      demurrage: Semos.percent(policy.demurrage_rate_bp),
      floor: Semos.amount(policy.member_floor_cents),
      history_spread: history_spread
    }
  end

  def history_spread = self.class.spread_text(policy.history_spread_months)

  # « 10 ans », « 18 mois » : l'étalement de l'historique, tel qu'on le dit.
  def self.spread_text(months)
    if (months % 12).zero?
      I18n.t("semos.charter.history_spread.years", count: months / 12)
    else
      I18n.t("semos.charter.history_spread.months", count: months)
    end
  end
end
