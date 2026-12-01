# ISC-201/202/230 — base des shells d'interface de la constellation. Une sous-classe
# déclare son app via `self.interface_key`. La garde d'accès réutilise
# `User#granted?` (#124) ; /network exige superadmin. Projecto n'hérite PAS d'ici
# (il vit à la racine, gouverné par Membership).
class InterfaceController < ApplicationController
  class_attribute :interface_key, instance_accessor: false, default: "projecto"

  layout "interface"

  before_action :enter_interface

  private

  def enter_interface
    Current.interface = self.class.interface_key
    guard_interface_access
  end

  def guard_interface_access
    key = self.class.interface_key
    if Interface::SUPERADMIN_SHELLS.include?(key)
      # #892 — la VRAIE raison. Ce refus empruntait « Réservé aux administrateurs
      # du hub », alors que la zone est réservée aux superadmins du RÉSEAU : un
      # admin de hub s'y voyait refuser l'accès par un message qui lui disait
      # qu'il l'avait.
      redirect_to root_path, alert: t("flash.tenancy.superadmins_only") unless Current.user&.superadmin?
    else
      require_interface_grant!(key) # ISC-202 — sans grant → refus (concern Tenancy)
    end
  end
end
