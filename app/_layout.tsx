import { Stack } from 'expo-router';
import { StatusBar } from 'react-native';
import { AuthProvider } from '../providers/auth-provider';

export default function RootLayout() {
  return (
    <AuthProvider>
      <StatusBar barStyle="light-content" />
      <Stack screenOptions={{ headerShown: false, contentStyle: { backgroundColor: '#101218' } }} />
    </AuthProvider>
  );
}
