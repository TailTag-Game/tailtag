# Account recovery

This runbook covers a player who cannot sign in to TailTag
([#571](https://github.com/TailTag-Game/tailtag/issues/571)). TailTag has no
passwords, so a player who loses every sign-in method cannot reset one.

Terms used here:

- A sign-in method is an email address, a Google account, an Apple account, or a
  passkey on the player's account.
- A session is a phone where the player is still signed in.

Requests reach the owner at `finn@finnthepanther.com`.

## What the player can do alone

Ask these questions first. Stop at the first yes.

1. Is the player still signed in on any phone? If yes, tell the player not to
   sign out. In the account menu, the player opens "Sign-in methods" and adds or
   changes a method there.
2. Can the player use another sign-in method on the account? If yes, the player
   signs in with it, and then opens "Sign-in methods".

## What the owner can do

1. Ask the player which email address the account uses. Ask whether the player
   still receives mail there.
2. If the player receives mail there, tell the player to choose "Sign in" and
   enter that address. Clerk sends a code, and the correct code signs the player
   in. The player can do this even if the account started with Google or Apple.
   For a private Apple address, the mail arrives at the address that the
   Apple Account forwards to.
3. If no code arrives, open the Clerk dashboard for the player's environment.
   Make sure that the address is on a user, and check for a delivery problem. If
   no user has the address, ask for the exact address again.
4. If the player no longer receives mail at any address on the account, there is
   no recovery. Say so, and tell the player that they can create a new account.

Do not do these things:

- Do not add or change an email address in Clerk for a player.
- Do not move suits, catches, or other game data to another account.
- Do not accept a handle, a display name, a suit name, a photo, or a catch as
  proof of identity. Other players can see most of these.
- Do not tell a player whether another person's address has an account.

The old account stays. Its handle stays in use, so the player needs a new handle.
If the player asks to delete the old account, the
[web request procedure](account-deletion.md#web-deletion-requests) applies. That
procedure also needs a reply from an address on the account.

Copy no email address, Clerk ID, handle, or name into an issue, a pull request,
or the repository.
