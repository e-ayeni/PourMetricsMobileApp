package com.example.pp_bluetooth_kit_flutter;

import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.util.function.Function;
import javax.crypto.Cipher;
import javax.crypto.spec.SecretKeySpec;

/** Compatibility with LeFu 4.6.13's encrypted configuration format.
 * The vendor key-derivation helper writes credentials to System.out even when
 * SDK logging is disabled. Decode privately, then use its JSON config API.
 * This preserves the vendor wire format; it is not a new encryption design.
 */
public final class LefuConfigurationDecoder {
    private LefuConfigurationDecoder() {}
    public static String decode(String appKey, String appSecret, String encrypted,
            Function<String, byte[]> base64) throws GeneralSecurityException {
        byte[] digest = MessageDigest.getInstance("MD5").digest(
                (appKey + appSecret).getBytes(StandardCharsets.UTF_8));
        StringBuilder hex = new StringBuilder();
        for (byte value : digest) {
            hex.append(Character.forDigit((value & 0xff) >>> 4, 16));
            hex.append(Character.forDigit(value & 15, 16));
        }
        byte[] key = hex.substring(10, 26).getBytes(StandardCharsets.UTF_8);
        byte[] ciphertext = base64.apply(new String(base64.apply(encrypted), StandardCharsets.UTF_8));
        Cipher cipher = Cipher.getInstance("AES/ECB/PKCS5Padding");
        cipher.init(Cipher.DECRYPT_MODE, new SecretKeySpec(key, "AES"));
        return new String(cipher.doFinal(ciphertext), StandardCharsets.UTF_8);
    }
}
