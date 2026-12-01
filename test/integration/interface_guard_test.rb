require "test_helper"

# ISC-202 (Anti) — un User sans grant qui force une route d'interface est refusé.
# Les shells d'interface (issue #128) n'existent pas encore ; on prouve la garde
# `require_interface_grant!` via un contrôleur-sonde et une route temporaire.
class InterfaceGuardTest < ActionDispatch::IntegrationTest
  class ProbeController < ApplicationController
    def show
      require_interface_grant!(:administratio)
      render(plain: "ok") unless performed?
    end
  end

  # with_routing réinitialise les cookies : on se connecte À L'INTÉRIEUR du bloc.
  def with_probe(&block)
    with_routing do |set|
      set.draw do
        root "projects#index"
        resource :session, only: %i[new create]
        get "interface_probe" => "interface_guard_test/probe#show"
      end
      block.call
    end
  end

  test "a user without the grant is refused" do
    with_probe do
      sign_in_as users(:one)
      get "/interface_probe"
      assert_redirected_to root_path
    end
  end

  test "a user with the grant passes" do
    # Tenancy résout le hub courant au premier membership : on grante sur CE hub.
    default_hub = users(:one).memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: users(:one), interface: "administratio", hub: default_hub)
    with_probe do
      sign_in_as users(:one)
      get "/interface_probe"
      assert_response :success
      assert_equal "ok", response.body
    end
  end
end
