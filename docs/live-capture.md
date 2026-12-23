# Live capture

iPhone doesn't let an app read messages. So that new bank messages reach Riyal by
themselves, you make one **Shortcuts** automation, once: *when a message containing OMR
arrives, run Riyal's Save Bank Message*. Riyal reads the message on the phone; nothing is
sent anywhere.

The app has a video of it on iOS 27, with the same steps under *Read the steps instead*:
**Settings › Live capture › Turn on live capture**.

- [On iOS 27](#on-ios-27)
- [On iOS 17 to 26](#on-ios-17-to-26)
- [Check that it works](#check-that-it-works)
- [If messages don't arrive](#if-messages-dont-arrive)

## On iOS 27

**1.** Open the **Shortcuts** app and tap **+** at the bottom.

<img src="live-capture/1-new.jpg" width="240" alt="All Shortcuts, with the + button at the bottom">

**2.** Under the search field, tap **Automation**. In the list, under *Communication*, choose
**Message**.

<img src="live-capture/2-message.jpg" width="240" alt="The list of automations, with Message under Communication">

**3.** Tap **Sender** and choose **Message** instead, so that it says *Message contains*. Then
tap **Text** beside it, type `OMR` and tap **✓**.

<img src="live-capture/3-omr.jpg" width="240" alt="When I receive a message where Message contains OMR">

**4.** In the search field at the bottom, type **Riyal** and tap **Save Bank Message**.

<img src="live-capture/4-riyal.jpg" width="240" alt="Searching for Riyal shows its action, Save Bank Message">

**5.** Tap **Text** in it, then **Select Variable**, then the **Message** tag under the
automation.

<img src="live-capture/5-variable.jpg" width="240" alt="Select Variable, with the Message tag between the automation and the action">

Tap the tag that is now in Text, and choose **Content**.

<img src="live-capture/5-content.jpg" width="240" alt="The list of what to get from the message, with Content ticked">

**6.** Do the same in **Sender**, and choose **Sender** at the end. Leave *Received At* empty.

<img src="live-capture/6-sender.jpg" width="240" alt="Text is set to Content and Sender to Sender">

**7.** Tap **ⓘ** at the bottom, then **Privacy**, and turn on **Allow Running When Locked**.
Without it, iPhone may ask you before each message is saved.

**8.** Tap the back arrow at the top. It is saved by itself, and shows in your shortcuts as
*Save Bank Message*.

<img src="live-capture/8-saved.jpg" width="240" alt="All Shortcuts, now with Save Bank Message">

If your bank writes **ر.ع** instead of OMR, make a second one with that in step 3.

## On iOS 17 to 26

1. Open **Shortcuts** and tap **Automation** at the bottom.
2. Tap **+** at the top, then choose **Message**.
3. Tap **Message Contains** and type `OMR`. If your bank writes ر.ع instead, make a second
   automation for it.
4. Choose **Run Immediately**, then tap **Next**.
5. Search for **Riyal** and tap **Save Bank Message**.
6. Tap **Text** and choose **Shortcut Input**, then tap it again and choose **Content**. Do
   the same in **Sender** and choose **Sender**, then tap **Done**.

## Check that it works

Ask someone to text you *OMR test*, or wait for your bank's next message. **Settings › Live
capture** lists every message the Shortcut handed over, and says beside each what became of
it. A friend's *OMR test* is listed and not read: there is no money moving in it.

The first message about money from a sender Riyal doesn't know asks whether it is your bank,
at the top of **Home** and in a notification. Tap **Add** and its messages are read, that one
too.

## If messages don't arrive

- **Nothing is listed.** The automation isn't running. Open it in Shortcuts and check that
  it says *Message contains OMR* and, on iOS 27, that *Allow Running When Locked* is on.
- **"The Shortcut ran without a message."** That's normal if you ran it yourself with ▶.
  Otherwise **Text** isn't set to the message's **Content** (step 5).
- **"It came without its sender."** Set **Sender** to the message's **Sender** (step 6).
- **"Riyal doesn't know this sender."** That message shows no money moving. When one does,
  Riyal asks; or add the sender yourself in **Settings › Lists**.
- **Two copies of Riyal** (SideStore's and TestFlight's) each have their own action: the
  automation saves messages to the copy whose action it runs.
