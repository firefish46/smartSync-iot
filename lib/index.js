const functions = require('firebase-functions');
const admin = require('firebase-admin');

admin.initializeApp();

exports.sendDoorbellNotification = functions.database.ref('/doorbell/status')
  .onUpdate(async (change, context) => {
    const status = change.after.val();
    
    if (status !== 'pressed') {
      return null; // Only send notification when status is 'pressed'
    }

    // Replace with your device's FCM token
    const registrationToken = '';

    const message = {
      notification: {
        title: 'Doorbell Alert',
        body: 'Someone is at the door!',
      },
      data: {
        click_action: 'FLUTTER_NOTIFICATION_CLICK',
        screen: 'DoorPage', // Directs to DoorPage
      },
      token: registrationToken,
    };

    try {
      await admin.messaging().send(message);
      console.log('Notification sent successfully');
    } catch (error) {
      console.error('Error sending notification:', error);
    }
    
    return null;
  });