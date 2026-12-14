# #569 — un dossier du coffre ouvert par UN lecteur. Calque de ColumnCollapse
# (ISC-131.4) : la présence de la ligne porte tout le sens, et l'état est privé —
# ouvrir un dossier ne change rien pour les autres membres du projet.
class FolderExpansion < ApplicationRecord
  belongs_to :user
  belongs_to :recording

  validates :user_id, uniqueness: { scope: :recording_id }

  # Ouvrir ou replier UN dossier pour CE lecteur, la règle écrite une fois pour l'écran v1 (`VaultFoldersController`)
  # et pour l'API (`PATCH /vaults/{id}/expansion`).
  #
  # Le point délicat est le repli quand « garder les dossiers ouverts » est actif. Basecamp éteint alors
  # l'interrupteur : le réglage suit l'intention, il ne la contredit pas. Mais l'éteindre nu replierait TOUS les
  # dossiers d'un coup, alors que le lecteur n'en a replié qu'un. On fige donc l'état des autres avant : ils restent
  # ouverts, seul celui qu'on vient de fermer se ferme.
  def self.basculer!(dossier, user, ouvert:)
    return dossier.expand!(user) if ouvert

    if user.keep_folders_open?
      (dossier.parent || dossier).children.active.where(recordable_type: "Vault").where.not(id: dossier.id)
                                 .each { |frere| frere.expand!(user) }
      user.update!(keep_folders_open: false)
    end
    dossier.collapse!(user)
  end
end
