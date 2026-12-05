require 'test_helper'

class FrontendSignInUrlTest < ActiveSupport::TestCase
  def sign_in_url(host: 'https://ontrack.example.edu', auth_token: 'one-time-token', username: 'student_1')
    AuthenticationHelpers.frontend_sign_in_url(host: host, auth_token: auth_token, username: username)
  end

  def test_token_goes_after_the_hash_not_in_the_query_string
    uri = URI.parse(sign_in_url)

    assert_equal '/sign_in', uri.path
    assert_nil uri.query
    assert_equal({ 'authToken' => 'one-time-token', 'username' => 'student_1' }, URI.decode_www_form(uri.fragment).to_h)
  end

  def test_the_part_a_browser_sends_to_the_server_holds_no_token
    uri = URI.parse(sign_in_url)
    sent_to_server = uri.request_uri

    assert_equal '/sign_in', sent_to_server
    assert_not_includes sent_to_server, 'one-time-token'
  end

  def test_values_are_encoded
    uri = URI.parse(sign_in_url(auth_token: 'a+b/c=&d', username: 'first last'))

    assert_equal({ 'authToken' => 'a+b/c=&d', 'username' => 'first last' }, URI.decode_www_form(uri.fragment).to_h)
  end

  def test_a_trailing_slash_on_the_host_is_dropped
    assert sign_in_url(host: 'https://ontrack.example.edu/').start_with?('https://ontrack.example.edu/sign_in#')
  end
end
