import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../theme/app_colors.dart';
import '../controllers/help_controller.dart';

class HelpView extends GetView<HelpController> {
  const HelpView({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      children: [
        Text('Help', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 14),
        // Port of `helpDialog()` (the old app's Help tab was just this
        // Call/WhatsApp prompt). Kept first so support is one tap away
        // without scrolling past the FAQ.
        _SupportCard(controller: controller),
        const SizedBox(height: 20),
        const _FaqSection('DEVICE & RECORDING'),
        const _FaqTile(
          question: 'The device won’t connect',
          answer: 'Make sure Bluetooth is on, the device is charged and switched on, and it’s within a metre of your phone. '
              'Allow the Nearby Devices (Bluetooth) permission when your phone asks. If it still fails, switch the device off and on '
              'and tap the device card on Home again.',
        ),
        const _FaqTile(
          question: 'How do I place the electrodes?',
          answer: 'Limb electrodes: RA and LA on the inside of the right and left wrists, RL and LL just above the right and left ankles. '
              'Chest electrodes: V1 and V2 in the 4th rib space at the right and left edges of the breastbone, V4 in the 5th rib space '
              'below the middle of the left collarbone, V3 halfway between V2 and V4, then V5 and V6 at the same level as V4 towards '
              'the left armpit. Clean the skin with an alcohol swab first.',
        ),
        const _FaqTile(
          question: '“Electrode off” or LEAD OFF appears while recording',
          answer: 'The electrode named in the banner is not touching the skin properly. Press it firmly onto clean, dry skin or use a '
              'fresh electrode — the banner clears once contact is good.',
        ),
        const _FaqTile(
          question: 'The ECG lines are noisy or jumpy',
          answer: 'Ask the patient to lie still, relax and not talk. Keep the phone and cables away from chargers and mains cables, and '
              'check that Filter is set to 0 to 40 Hz (tap the Filter & Gain icon on the live screen, or Settings).',
        ),
        const _FaqTile(
          question: 'How long should I record?',
          answer: 'At least 20 seconds. The ring around the Stop button turns green when you have recorded enough; you can record '
              'longer for a steadier trace.',
        ),
        const _FaqTile(
          question: '“Recording too short” or “Not enough ECG data received”',
          answer: 'Recording too short: record again for 20 seconds or more. Not enough ECG data received: too little signal reached '
              'the phone — bring the device closer, check its battery and connection, then record again.',
        ),
        const _FaqTile(
          question: 'Can I choose which part of the recording goes into the report?',
          answer: 'Yes. After you tap Stop, drag the slider under the charts to review the whole recording. The section shown on screen '
              'is the one used for the report when you tap Save Report — pick a clean, steady section.',
        ),
        const _FaqTile(
          question: 'What are Filter and Gain?',
          answer: 'Filter removes electrical noise: 0 to 40 Hz (recommended) removes most of it, 50 Hz Notch removes mains hum only, '
              'No shows the raw signal. Gain sets the wave height: 1 is the standard 10 mm/mV, 2 makes small waves bigger, 0.5 makes '
              'very large waves smaller.',
        ),
        const _FaqTile(
          question: 'What is Test mode?',
          answer: 'Test mode (Settings › Mode) records the device’s built-in calibration signal instead of the patient, to check the '
              'device is working. Never use it for a patient — switch Mode back to ECG before recording.',
        ),
        const SizedBox(height: 10),
        const _FaqSection('REPORTS'),
        const _FaqTile(
          question: 'Where are my reports?',
          answer: 'Open the Reports tab. Search by patient name or ID, or tap the Filters icon to show reports by status or date. '
              'Tap a report to open it.',
        ),
        const _FaqTile(
          question: 'How do I share or print a report?',
          answer: 'Open the report and tap the Share icon to send the PDF by WhatsApp, email or any other app, or Print to print it. '
              'You can also share straight from the report card in the Reports tab.',
        ),
        const _FaqTile(
          question: 'How do I get a report reviewed?',
          answer: 'Tap Sent to Reporting on the report card in the Reports tab. To send every new report automatically, turn on '
              'Auto Sent to Reporting in Settings. Each review uses one report from your reporting plan.',
        ),
        const _FaqTile(
          question: 'Can I correct patient details after recording?',
          answer: 'Yes. Open Settings › Load Data, choose the recording, tap Edit Patient to correct the details, then tap Save to '
              'create the report again.',
        ),
        const _FaqTile(
          question: 'Can I record without internet?',
          answer: 'Yes. Recordings and reports are saved on your phone and upload by themselves when you are back online.',
        ),
        const _FaqTile(
          question: 'A report didn’t upload',
          answer: 'It is safe on this phone and uploads automatically once you’re online. Open Settings › Offline Reports to see '
              'what is waiting, then tap Retry All.',
        ),
        const SizedBox(height: 10),
        const _FaqSection('ACCOUNT & SETTINGS'),
        const _FaqTile(
          question: 'How do I add my hospital logo and signature to reports?',
          answer: 'Open Settings › My Profile. Under Report branding, add your hospital logo and draw or upload your signature, then '
              'tap Save Changes. Your hospital name, doctor name and address from the same screen also appear on every new report.',
        ),
        const _FaqTile(
          question: 'What is the number at the top of Home?',
          answer: 'It is how many doctor-reviewed reports are left in your reporting plan. When it reaches 0, tap it and choose '
              'Recharge Now to pay with the QR code shown.',
        ),
        const _FaqTile(
          question: 'How do I change the report layout?',
          answer: 'In Settings › Report type, choose the layout: Simultaneous or Sequential, 4x3 or 6x2. Long lead '
              'sets which lead is shown in the long strip at the bottom of a 4x3 report.',
        ),
        const _FaqTile(
          question: 'How do I enter patient details after recording instead of before?',
          answer: 'Turn off Patient info before recording in Settings. The app then opens the live screen straight away and asks for '
              'patient details just before it creates the report.',
        ),
        const _FaqTile(
          question: 'How do I sign out?',
          answer: 'Open Settings › My Account and tap Sign out. You will need your email and password to sign in again.',
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Colors.white, border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(16)),
          child: Row(
            children: [
              const Icon(Icons.replay_circle_filled_outlined, color: AppColors.brandRed),
              const SizedBox(width: 12),
              const Expanded(child: Text('Watch the getting-started walkthrough again', style: TextStyle(fontWeight: FontWeight.w700))),
              TextButton(onPressed: controller.replayWalkthrough, child: const Text('Replay')),
            ],
          ),
        ),
        const SizedBox(height: 10),
        const SizedBox(height: 16),
        const Text(
          'Kavitul Technologies Pvt. Ltd.\nsupport@drcardio.in',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.muted2, fontSize: 12, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

class _FaqTile extends StatelessWidget {
  const _FaqTile({required this.question, required this.answer});
  final String question;
  final String answer;

  @override
  Widget build(BuildContext context) {
    // A Material (not a coloured Container) so the tile's tap ripple shows.
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(side: const BorderSide(color: AppColors.border), borderRadius: BorderRadius.circular(14)),
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            title: Text(question, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [Text(answer, style: const TextStyle(color: AppColors.muted, fontSize: 13, height: 1.5))],
          ),
        ),
      ),
    );
  }
}

class _FaqSection extends StatelessWidget {
  const _FaqSection(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 0, 0, 8),
      child: Text(title, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.1, color: AppColors.muted2)),
    );
  }
}

class _SupportCard extends StatelessWidget {
  const _SupportCard({required this.controller});
  final HelpController controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(color: Colors.white, border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.support_agent, color: AppColors.brandRed, size: 22),
              SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Need help?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                    SizedBox(height: 2),
                    Text('Call or chat with our support team', style: TextStyle(color: AppColors.muted, fontSize: 12.5, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: controller.callSupport,
                  icon: const Icon(Icons.call, size: 18),
                  label: const Text('Call'),
                  style: FilledButton.styleFrom(backgroundColor: AppColors.brandRed, foregroundColor: Colors.white),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: controller.chatOnWhatsApp,
                  icon: const Icon(Icons.chat, size: 18),
                  label: const Text('WhatsApp'),
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1FAF5A), foregroundColor: Colors.white),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
