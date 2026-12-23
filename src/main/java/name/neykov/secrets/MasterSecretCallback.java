package name.neykov.secrets;

import java.io.FileWriter;
import java.io.IOException;
import java.io.Writer;
import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.nio.ByteBuffer;
import java.security.Key;
import java.time.Instant;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.logging.Level;
import java.util.logging.Logger;

import javax.crypto.SecretKey;
import javax.net.ssl.SSLSession;

//Secrets file format:
//https://github.com/boundary/wireshark/blob/d029f48e4fd74b09848fc309630e5dfdc5d602f2/epan/dissectors/packet-ssl-utils.c#L4164-L4182
public class MasterSecretCallback {
    private static final Logger log = Logger.getLogger(MasterSecretCallback.class.getName());
    private static final String NL = System.getProperty("line.separator");

    private static String secretsFileName;
    public static void setSecretsFileName(String secretsFileName) {
        MasterSecretCallback.secretsFileName = secretsFileName;
    }

    private static final DateTimeFormatter UTC_MICROS_FORMAT =
            DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSSSSS'Z'").withZone(ZoneOffset.UTC);

    /** Returns the current UTC date and time with microseconds, e.g. 2026-12-23T03:10:27.553123Z */
    // Thread.getId is deprecated but the alternative isn't available until Java 19.
    @SuppressWarnings("deprecation")
    public static String getLinePrefix() {
        return "[" + UTC_MICROS_FORMAT.format(Instant.now()) + "] [0x" + Long.toHexString(Thread.currentThread().getId()) + "] extract-tls-secrets: ";
    }

    public static void onMasterSecret(SSLSession sslSession, Key masterSecret) {
        try {
            String sessionKey = bytesToHex(sslSession.getId());
            String masterKey = bytesToHex(masterSecret.getEncoded());
            write("RSA Session-ID:" + sessionKey + " Master-Key:" + masterKey);
            write(getLinePrefix() + "SSLSessionImpl.setMasterSecret called with sessionID: " + sessionKey + ", cipher suite: " + sslSession.getCipherSuite() + ", host: " + sslSession.getPeerHost() + ", port: " + sslSession.getPeerPort());
        } catch (Exception e) {
            try {
                write(getLinePrefix() + "onMasterSecret received exception: " + e);
            } catch (IOException e1) {
            }
            log.log(Level.WARNING, "Error retrieving master secret from " + sslSession, e);
        }
    }

    public static void onCalculateKeys(SSLSession sslSession, Object randomCookie, Key masterSecret) {
        try {
            String sessionKey = bytesToHex(sslSession.getId());
            String clientRandom = bytesToHex((byte[])get(randomCookie, "random_bytes"));
            String masterKey = bytesToHex(masterSecret.getEncoded());
            write("CLIENT_RANDOM " + clientRandom + " " + masterKey);
            write(getLinePrefix() + "Handshaker.calculateConnectionKeys called with sessionID: " + sessionKey + ", cipher suite: " + sslSession.getCipherSuite() + ", host: " + sslSession.getPeerHost() + ", port: " + sslSession.getPeerPort());
        } catch (Exception e) {
            try {
                write(getLinePrefix() + "onCalculateKeys received exception: " + e);
            } catch (IOException e1) {
            }
            log.log(Level.WARNING, "Error retrieving master secret from " + sslSession, e);
        }
    }

    private static Map<String, String> TLS13_SECRET_NAMES;
    static {
        Map<String, String> secrets = new HashMap<String, String>();

        // TLS 1.1
        secrets.put("TlsMasterSecret", "CLIENT_RANDOM");

        // TLS 1.3
        secrets.put("TlsClientEarlyTrafficSecret", "CLIENT_EARLY_TRAFFIC_SECRET");
        secrets.put("TlsEarlyExporterMasterSecret", "EARLY_EXPORTER_SECRET");
        secrets.put("TlsClientHandshakeTrafficSecret", "CLIENT_HANDSHAKE_TRAFFIC_SECRET");
        secrets.put("TlsServerHandshakeTrafficSecret", "SERVER_HANDSHAKE_TRAFFIC_SECRET");
        secrets.put("TlsClientAppTrafficSecret", "CLIENT_TRAFFIC_SECRET_0");
        secrets.put("TlsServerAppTrafficSecret", "SERVER_TRAFFIC_SECRET_0");
        secrets.put("TlsExporterMasterSecret", "EXPORTER_SECRET");

        TLS13_SECRET_NAMES = Collections.unmodifiableMap(secrets);
    }

    // context is of type HandshakeContext
    public static void onKeyDerivation(Object context, SecretKey key) {
        String secretName = TLS13_SECRET_NAMES.get(key.getAlgorithm());
        if (secretName == null) {
            return;
        }
        try {
            Object clientRandom = get(context, "clientHelloRandom");
            String clientRandomBytes = bytesToHex((byte[]) get(clientRandom, "randomBytes"));
            write(secretName + " " + clientRandomBytes + " " + bytesToHex(key.getEncoded()));

            Object handshakeSession = get(context, "handshakeSession");
            if (handshakeSession != null) {

            }
            // write(getLinePrefix() + "SSLTrafficKeyDerivation.createKeyDerivation called with ");
        } catch (Exception e) {
            try {
                write(getLinePrefix() + "onKeyDerivation received exception: " + e);
            } catch (IOException e1) {
            }
            log.log(Level.WARNING, "Error retrieving client random secret from " + context, e);
        }
    }

    // Finished$T12FinishedConsumer.onConsumeFinished or Finished$T13FinishedConsumer.onConsumeFinished called
    // context is of type sun.security.ssl.ServerHandshakeContext
    public static void onConsumeFinishedServer(Object context, ByteBuffer message) {
        try {
            if (context != null) {
                Object handshakeCredentials = get(context, "handshakeCredentials");
                if (handshakeCredentials != null) {
                    String namedGroups = "";

                    @SuppressWarnings("unchecked")
                    List<Object> castHandshakeCredentials = (List<Object>) handshakeCredentials;

                    for (Object handshakeCredential : castHandshakeCredentials) {
                        if (handshakeCredential != null) {
                            Method getNamedGroup = handshakeCredential.getClass().getMethod("getNamedGroup");
                            getNamedGroup.setAccessible(true);
                            Object getNamedGroupResult = getNamedGroup.invoke(handshakeCredential);
                            if (getNamedGroupResult != null) {
                                // This is a String
                                Object namedGroupName = get(getNamedGroupResult, "name");
                                if (namedGroupName != null) {
                                    if (namedGroups.length() > 0) {
                                        namedGroups += ",";
                                    }
                                    namedGroups += namedGroupName.toString();
                                }
                            }
                        }
                    }

                    if (namedGroups.length() > 0) {

                        // Unclear if getting the peer port works

                        // Now let's get more details about the session
                        Object handshakeSessionObject = get(context, "handshakeSession");
                        if (handshakeSessionObject instanceof SSLSession) {
                            SSLSession sslSession = (SSLSession) handshakeSessionObject;
                            String sessionKey = bytesToHex(sslSession.getId());

                            write(getLinePrefix() + "ServerHandshakeContext.handshakeSession sessionID: " + sessionKey + ", cipher suite: " + sslSession.getCipherSuite() + ", host: " + sslSession.getPeerHost() + ", port: " + sslSession.getPeerPort());

                            // TransportContext
                            Object transportContext = get(context, "conContext");
                            if (transportContext != null) {
                                // SSLTransport
                                Object transport = get(transportContext, "transport");
                                if (transport != null) {
                                    Method getPeerHost = transport.getClass().getMethod("getPeerHost");
                                    getPeerHost.setAccessible(true);
                                    Object peerHost = getPeerHost.invoke(transport);
                                    if (peerHost != null) {
                                        write(getLinePrefix() + "TransportContext.SSLTransport peer host: " + peerHost);
                                    }
                                }
                            }
                        }

                        write(getLinePrefix() + "ServerHandshakeContext.handshakeCredentials named groups shows: " + namedGroups);
                    }
                }
            }
        } catch (Exception e) {
            try {
                write(getLinePrefix() + "onConsumeFinishedServer received exception: " + e);
            } catch (IOException e1) {
            }
            log.log(Level.SEVERE, "Error in onConsumeFinishedServer", e);
        }
    }

    private static synchronized void write(String secret) throws IOException {
        Writer out = new FileWriter(secretsFileName, true);
        out.write(secret);
        out.write(NL);
        out.close();
    }

    private final static char[] hexArray = "0123456789ABCDEF".toCharArray();
    private static String bytesToHex(byte[] bytes) {
        char[] hexChars = new char[bytes.length * 2];
        for (int j = 0; j < bytes.length; j++) {
            int v = bytes[j] & 0xFF;
            hexChars[j * 2] = hexArray[v >>> 4];
            hexChars[j * 2 + 1] = hexArray[v & 0x0F];
        }
        return new String(hexChars);
    }

    private static Object get(Object newObj, String field) throws IllegalAccessException, NoSuchFieldException {
        Class<?> type = newObj.getClass();
        while (type != null) {
            try {
                Field f = type.getDeclaredField(field);
                f.setAccessible(true);
                return f.get(newObj);
            } catch (NoSuchFieldException e) {
                type = type.getSuperclass();
            }
        }
        throw new NoSuchFieldException(field);
    }
}
