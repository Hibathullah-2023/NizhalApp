importScripts("https://www.gstatic.com/firebasejs/10.9.0/firebase-app-compat.js");
importScripts("https://www.gstatic.com/firebasejs/10.9.0/firebase-messaging-compat.js");

firebase.initializeApp({
  apiKey: "AIzaSyA5IuxclQEMdXg57sv6RHah65R3g2TXIvs",
  appId: "1:968194436942:web:5806e60b3dd24bbd6fb81f",
  messagingSenderId: "968194436942",
  projectId: "zooplehackathon",
  authDomain: "zooplehackathon.firebaseapp.com",
  storageBucket: "zooplehackathon.firebasestorage.app"
});

const messaging = firebase.messaging();

messaging.onBackgroundMessage((payload) => {
  console.log("Received background message ", payload);
  const notificationTitle = payload.notification.title;
  const notificationOptions = {
    body: payload.notification.body,
    icon: "/icons/Icon-192.png"
  };
  return self.registration.showNotification(notificationTitle, notificationOptions);
});
