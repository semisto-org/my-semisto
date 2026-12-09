# v2 : « Mon herbier » de l'Espace Membre (refonte « forêt comestible »), comme
# l'écran My Semisto `MySemisto::HerbariumController#show` : un tampon par
# activité vécue, rangé par année, et les cercles vides des rendez-vous à venir.
#
# Aucune règle n'est réécrite ici : les tampons sont ceux de
# `MySemisto::Herbarium` (activités où le membre est inscrit, missions dont
# l'engagement est accepté), leurs dates sont écrites comme la vue v1
# (`herbarium/_stamp`). L'accueil (`AccueilMembre#herbier`) en montre le bandeau
# avec le même `tampon`.
# Les liens vers un écran pas encore porté en v2 mènent au portail v1 (/my/…).
class HerbierMembre
  # Un tampon : cueilli (le disque du pôle, l'année, la plante) ou à cueillir.
  # L'année d'un cercle vide ne se dit que si ce n'est pas l'année en cours.
  def self.tampon(stamp, today:)
    date = I18n.l(stamp.on, format: stamp.to_collect && stamp.year != today.year ? "%-d %B %Y" : "%-d %B")
    {
      cle: stamp.key,
      pole: stamp.pole.to_s,
      titre: stamp.title,
      date: stamp.to_collect ? I18n.t("my_semisto.herbarium.collect_on", date: date) : date,
      annee: stamp.year,
      plante: stamp.plant,
      inclinaison: stamp.tilt,
      a_cueillir: stamp.to_collect,
      lien: lien(stamp.href)
    }
  end

  # La fiche d'une activité est portée en v2 ; le reste mène encore au portail v1.
  def self.lien(href)
    return nil unless href
    href.start_with?("/academy/") ? href.sub(%r{\A/academy/}, "/app/member/activities/") : "/my#{href}"
  end

  attr_reader :member

  def initialize(user, today: Date.current, impersonation: false)
    @member = MemberActor.of(user)
    @today = today
    @impersonation = impersonation
  end

  def introuvable? = member.nil?

  # Réservé aux membres de l'association (`require_asbl_member!`), sauf en prise d'identité.
  def autorise? = @impersonation || member.asbl_member?

  def as_json(*)
    herbarium = MySemisto::Herbarium.new(member, today: @today)
    tampon = ->(s) { self.class.tampon(s, today: @today) }
    {
      vide: herbarium.empty?,
      compteurs: { cueillis: herbarium.collected.size, depuis: herbarium.since_year, a_cueillir: herbarium.to_collect.size },
      a_cueillir: herbarium.to_collect.map(&tampon),
      annees: herbarium.by_year.map { |annee, stamps| { annee: annee, tampons: stamps.map(&tampon) } },
      # « Voir mes activités » de l'herbier vide : pas pour qui n'est que formateur (`my_semisto_trainings_entry?`).
      activites: !MySemisto::TrainerActivities.for(member).any? || MySemisto::AccessibleActivities.for(member).beyond_training_any?
    }
  end
end
