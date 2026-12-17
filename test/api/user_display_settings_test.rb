# frozen_string_literal: true

require 'test_helper'

class UserDisplaySettingsTest < ActiveSupport::TestCase
  include Rack::Test::Methods
  include TestHelpers::AuthHelper
  include TestHelpers::JsonHelper

  def app
    Rails.application
  end

  def setup
    @user = FactoryBot.create(:user)
    @other_user = FactoryBot.create(:user)
  end

  def test_default_display_settings_exposed_on_user
    add_auth_header_for user: @user
    get "/api/users/#{@user.id}"

    assert_equal 200, last_response.status, last_response_body
    assert_equal 'system', last_response_body['theme_preference']
    assert_equal 'medium', last_response_body['text_size']
    assert_equal false, last_response_body['dyslexia_font']
    assert_equal false, last_response_body['high_contrast']
    assert_equal false, last_response_body['reduced_motion']
  end

  def test_user_can_update_display_and_accessibility_settings
    add_auth_header_for user: @user

    put "/api/users/#{@user.id}", {
      user: {
        theme_preference: 'dark',
        text_size: 'extra_large',
        dyslexia_font: true,
        high_contrast: true,
        reduced_motion: true
      }
    }

    assert_equal 200, last_response.status, last_response_body
    assert_equal 'dark', last_response_body['theme_preference']
    assert_equal 'extra_large', last_response_body['text_size']
    assert_equal true, last_response_body['dyslexia_font']
    assert_equal true, last_response_body['high_contrast']
    assert_equal true, last_response_body['reduced_motion']

    @user.reload
    assert_equal 'dark', @user.theme_preference
    assert_equal 'extra_large', @user.text_size
    assert @user.dyslexia_font
    assert @user.high_contrast
    assert @user.reduced_motion
  end

  def test_invalid_theme_or_text_size_is_rejected
    add_auth_header_for user: @user

    put "/api/users/#{@user.id}", {
      user: {
        theme_preference: 'neon'
      }
    }
    assert_equal 400, last_response.status, last_response_body

    put "/api/users/#{@user.id}", {
      user: {
        text_size: 'giant'
      }
    }
    assert_equal 400, last_response.status, last_response_body
  end

  def test_user_cannot_update_another_users_display_settings
    add_auth_header_for user: @other_user

    put "/api/users/#{@user.id}", {
      user: {
        theme_preference: 'dark'
      }
    }
    assert_equal 403, last_response.status, last_response_body
  end
end
