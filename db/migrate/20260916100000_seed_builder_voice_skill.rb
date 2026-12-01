# ISC-1170 (#1185) — LE SAVOIR DE TON DU BUILDER, POSÉ EN PRODUCTION.
#
# Une migration de DONNÉES et pas de schéma : la table existe depuis ISC-618,
# c'est la ligne qui manque. Elle est ici plutôt que dans les seuls seeds parce
# que la production ne rejoue pas `db:seed` — et sans cette ligne, Nova
# accueillerait les gens avec le corps de secours écrit en dur, que personne ne
# pourrait corriger depuis l'écran des savoirs.
#
# `NovaBuilderVoice.ensure_skill!` est idempotent ET non destructeur : rejouée
# après une retouche de l'équipe, elle ne réécrit rien.
class SeedBuilderVoiceSkill < ActiveRecord::Migration[8.1]
  def up
    NovaBuilderVoice.ensure_skill!
  end

  # Irréversible par choix : redescendre supprimerait un texte que l'équipe a
  # peut-être retouché entre-temps. Le savoir se retire depuis l'écran.
  def down = nil
end
