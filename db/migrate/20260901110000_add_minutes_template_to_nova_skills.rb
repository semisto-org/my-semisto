# T8 Réunions (ISC-835, #997) — le GABARIT DE COMPTE RENDU est un NovaSkill.
#
# D4 : les savoirs de Nova sont des NovaSkills du hub, édités en Adminland. Un
# gabarit de CR n'est rien d'autre — un texte qui décrit la STRUCTURE constante
# attendue. On ne crée donc ni table, ni écran parallèle : on ajoute au savoir
# existant DEUX colonnes qui disent à quoi il sert.
#
#   • `kind` — « savoir » (le catalogue collé au prompt système de Nova, régime
#     inchangé) ou « minutes_template » (un gabarit, appliqué au moment de
#     rédiger un CR et JAMAIS collé au système : il n'a rien à dire au reste de
#     la conversation) ;
#   • `meeting_type_id` — nul = le gabarit PAR DÉFAUT du hub, renseigné = le
#     gabarit de CE type de réunion, qui prime quand il existe.
#
# `on_delete: :cascade` : supprimer un type de réunion emporte son gabarit — un
# gabarit orphelin ne s'appliquerait plus jamais à rien.
class AddMinutesTemplateToNovaSkills < ActiveRecord::Migration[8.1]
  def change
    add_column :nova_skills, :kind, :string, null: false, default: "savoir"
    add_reference :nova_skills, :meeting_type, foreign_key: { on_delete: :cascade }
    # L'index qui sert LA lecture du résolveur : « le gabarit de ce hub, pour ce
    # type ». Un index simple sur hub_id en serait le préfixe — il existe déjà,
    # on le laisse : il sert le catalogue des savoirs, requête distincte.
    add_index :nova_skills, [ :hub_id, :kind, :meeting_type_id ], name: "index_nova_skills_on_hub_kind_meeting_type"
  end
end
