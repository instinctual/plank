#include "src/auth/web_auth.h"

#include <chrono>
#include <cstdint>
#include <gtest/gtest.h>
#include <memory>
#include <pwd.h>
#include <string>
#include <unistd.h>
#include <utility>
#include <vector>

namespace auth = plank::auth;

namespace {
  struct fake_state_t {
    std::uint64_t transaction_id = 0;
    std::string username;
    std::string remote_host;
    std::vector<std::string> responses;
    int destroyed = 0;
  };

  class fake_conversation_t: public auth::conversation_i {
  public:
    explicit fake_conversation_t(std::shared_ptr<fake_state_t> state):
        state_ {std::move(state)} {
    }

    ~fake_conversation_t() override {
      ++state_->destroyed;
    }

    auth::step_t begin(std::uint64_t transaction_id, std::string_view username, std::string_view remote_host) override {
      state_->transaction_id = transaction_id;
      state_->username = username;
      state_->remote_host = remote_host;
      return {
        auth::step_t::state_e::challenge,
        {{1, "Password: "}},
        auth::phase_e::authenticate,
        0,
      };
    }

    auth::step_t respond(std::vector<std::string> responses) override {
      state_->responses = std::move(responses);
      return {
        auth::step_t::state_e::authenticated,
        {},
        auth::phase_e::authenticated,
        0,
      };
    }

    void cancel() noexcept override {}

  private:
    std::shared_ptr<fake_state_t> state_;
  };
}  // namespace

TEST(WebAuthManager, BindsConversationAndTokenToRemotePeer) {
  auto state = std::make_shared<fake_state_t>();
  std::vector<std::string> random_values {"conversation", "token"};
  auth::web_auth_manager_t manager {
    [state]() {
      return std::make_unique<fake_conversation_t>(state);
    },
    [&random_values](std::size_t) {
      std::string value = random_values.front();
      random_values.erase(random_values.begin());
      return value;
    },
  };

  const auto challenge = manager.begin("test-user", "198.51.100.250");
  ASSERT_EQ(challenge.state, auth::step_t::state_e::challenge);
  EXPECT_EQ(challenge.conversation_id, "conversation");
  ASSERT_EQ(challenge.prompts.size(), 1);
  EXPECT_EQ(challenge.prompts.front().text, "Password: ");
  EXPECT_NE(state->transaction_id, 0);
  EXPECT_EQ(state->username, "test-user");
  EXPECT_EQ(state->remote_host, "198.51.100.250");

  EXPECT_EQ(manager.respond("conversation", "198.51.100.99", {"wrong-peer"}).state, auth::step_t::state_e::denied);
  const auto success = manager.respond("conversation", "198.51.100.250", {"secret"});
  EXPECT_EQ(success.state, auth::step_t::state_e::authenticated);
  EXPECT_EQ(success.session_token, "token");
  ASSERT_EQ(state->responses.size(), 1);
  EXPECT_EQ(state->responses.front(), "secret");
  EXPECT_TRUE(manager.authorize("token", "198.51.100.250"));
  EXPECT_FALSE(manager.authorize("token", "198.51.100.99"));
  ASSERT_TRUE(manager.identity("token", "198.51.100.250"));
  EXPECT_EQ(*manager.identity("token", "198.51.100.250"), "test-user");
  EXPECT_FALSE(manager.identity("token", "198.51.100.99"));
  EXPECT_FALSE(manager.claim("token", "198.51.100.99"));
  auto session = manager.claim("token", "198.51.100.250");
  ASSERT_TRUE(session);
  EXPECT_EQ(manager.claim("token", "198.51.100.250"), session);
  EXPECT_EQ(*manager.identity("token", "198.51.100.250"), "test-user");
  manager.cancel("token");
  EXPECT_FALSE(manager.authorize("token", "198.51.100.250"));
  EXPECT_EQ(state->destroyed, 0);
  session.reset();
  EXPECT_EQ(state->destroyed, 1);
}

TEST(WebAuthManager, CannotReclaimSessionAfterTheLastStreamEnds) {
  auto state = std::make_shared<fake_state_t>();
  std::vector<std::string> random_values {"conversation", "token"};
  auth::web_auth_manager_t manager {
    [state]() {
      return std::make_unique<fake_conversation_t>(state);
    },
    [&random_values](std::size_t) {
      auto value = random_values.front();
      random_values.erase(random_values.begin());
      return value;
    },
  };

  ASSERT_EQ(manager.begin("test-user", "client").state, auth::step_t::state_e::challenge);
  ASSERT_EQ(manager.respond("conversation", "client", {"secret"}).state, auth::step_t::state_e::authenticated);
  {
    auto session = manager.claim("token", "client");
    ASSERT_TRUE(session);
  }
  EXPECT_EQ(state->destroyed, 1);
  EXPECT_FALSE(manager.authorize("token", "client"));
  EXPECT_FALSE(manager.claim("token", "client"));
}

TEST(WebAuthManager, ExpiresPendingConversation) {
  auto state = std::make_shared<fake_state_t>();
  auto now = auth::web_auth_manager_t::clock_t::time_point {};
  auth::web_auth_manager_t manager {
    [state]() {
      return std::make_unique<fake_conversation_t>(state);
    },
    [](std::size_t) {
      return "conversation";
    },
    [&now]() {
      return now;
    },
    std::chrono::seconds {2},
    std::chrono::seconds {3},
  };
  ASSERT_EQ(manager.begin("test-user", "client").state, auth::step_t::state_e::challenge);
  now += std::chrono::seconds {3};
  manager.expire();
  EXPECT_EQ(state->destroyed, 1);
  EXPECT_EQ(manager.respond("conversation", "client", {"secret"}).state, auth::step_t::state_e::denied);
}

TEST(WebAuthManager, GeneratesSecureIdentifiersWithinBounds) {
  EXPECT_TRUE(auth::secure_random_hex(0).empty());
  EXPECT_TRUE(auth::secure_random_hex(65).empty());
  const auto value = auth::secure_random_hex(32);
  EXPECT_EQ(value.size(), 64);
  EXPECT_TRUE(value.find_first_not_of("0123456789abcdef") == std::string::npos);
}

TEST(WebAuthManager, ResolvesOnlyValidOperatingSystemAccounts) {
  const passwd *account = getpwuid(geteuid());
  ASSERT_NE(account, nullptr);
  ASSERT_NE(account->pw_name, nullptr);
  EXPECT_EQ(auth::account_uid(account->pw_name), account->pw_uid);
  EXPECT_FALSE(auth::account_uid("__plank_missing_account__"));
  EXPECT_FALSE(auth::account_uid(""));

  std::string embedded_nul {account->pw_name};
  embedded_nul.push_back('\0');
  embedded_nul.append("another-account");
  EXPECT_FALSE(auth::account_uid(embedded_nul));
}

TEST(WebAuthManager, WakeProofIsSingleUseAndCannotCrossStreams) {
  auto state = std::make_shared<fake_state_t>();
  using manager_t = auth::web_auth_manager_t;
  auto now = manager_t::clock_t::time_point {};
  manager_t manager {
    [state]() { return std::make_unique<fake_conversation_t>(state); },
    auth::secure_random_hex,
    [&now]() { return now; },
  };
  const std::string challenge = "60e05bd1b195af2f94112fa7197a5c88289058840ce7c6df9693756bc6250f55";
  const std::string proof(64, '0');
  const auto login = [&]() {
    const auto prompt = manager.begin("test-user", "peer");
    return manager.respond(prompt.conversation_id, "peer", {"secret"}).session_token;
  };

  auto old = login();
  auto live = manager.claim(old, "peer");
  ASSERT_TRUE(live);
  EXPECT_TRUE(manager.issue_wake(old, "other", challenge).empty());
  EXPECT_TRUE(manager.issue_wake(old, "peer", "bad").empty());
  auto ticket = manager.issue_wake(old, "peer", challenge);
  ASSERT_EQ(ticket.size(), 64U);
  EXPECT_FALSE(manager.authorize(old, "peer"));
  now += std::chrono::hours {2};
  EXPECT_EQ(manager.wake(ticket, proof, "peer"), std::string {});
  manager.park_for_wake(ticket);
  live.reset();
  now += std::chrono::seconds {299};
  EXPECT_FALSE(manager.wake(ticket, proof, "other"));
  EXPECT_FALSE(manager.wake(ticket, std::string(64, '1'), "peer"));
  EXPECT_FALSE(manager.wake("", proof, "peer"));
  auto fresh = manager.wake(ticket, proof, "peer");
  ASSERT_TRUE(fresh && !fresh->empty());
  EXPECT_FALSE(manager.may_take_over(*fresh));
  EXPECT_FALSE(manager.wake(ticket, proof, "peer"));
  EXPECT_FALSE(manager.claim(*fresh, "other"));
  auto next = manager.claim(*fresh, "peer");
  ASSERT_TRUE(next);
  const auto rotated = manager.issue_wake(*fresh, "peer", challenge);
  ASSERT_NE(rotated, ticket);
  manager.park_for_wake(ticket);
  EXPECT_FALSE(manager.wake(ticket, proof, "peer"));
  manager.park_for_wake(rotated);
  next.reset();
  now += std::chrono::minutes {5};
  manager.expire();
  EXPECT_EQ(state->destroyed, 1);
  EXPECT_FALSE(manager.wake(rotated, proof, "peer"));

  old = login();
  live = manager.claim(old, "peer");
  ticket = manager.issue_wake(old, "peer", challenge);
  live.reset();  // No transport loss on explicit disconnect.
  EXPECT_FALSE(manager.wake(ticket, proof, "peer"));
  old = login();
  live = manager.claim(old, "peer");
  ticket = manager.issue_wake(old, "peer", challenge);
  manager.park_for_wake(ticket);
  live.reset();
  auto replacement = manager.claim(login(), "peer");
  ASSERT_TRUE(replacement);
  manager.park_for_wake(ticket);
  EXPECT_FALSE(manager.wake(ticket, proof, "peer"));
  replacement.reset();
  EXPECT_EQ(state->destroyed, 4);
}
