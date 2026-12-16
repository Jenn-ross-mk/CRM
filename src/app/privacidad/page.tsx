import type { Metadata } from 'next';

export const metadata: Metadata = {
  title: 'Política de privacidad | Akar Automotores',
  description: 'Cómo Akar Automotores trata los datos de las personas que nos escriben por WhatsApp, Instagram y Messenger.',
};

const CONTACTO = 'marketing@akar.com.ar';

// Página pública (sin login): la piden Meta y los clientes que escriben al asistente virtual.
export default function PoliticaDePrivacidad() {
  return (
    <main className="legal">
      <article className="legal-card">
        <div className="login-logo">A</div>
        <h1>Política de privacidad</h1>
        <p className="legal-fecha">Akar Automotores · Última actualización: diciembre de 2026</p>

        <p>
          En Akar Automotores, concesionario oficial Chevrolet en Chubut, atendemos por WhatsApp, Instagram y
          Messenger, a veces con la ayuda de un asistente virtual. Esta política explica qué datos guardamos cuando
          nos escribís, para qué los usamos y cómo podés pedir que los corrijamos o los borremos.
        </p>

        <h2>Qué datos guardamos</h2>
        <ul>
          <li>Tu nombre (el de tu perfil y el que nos digas en la conversación) y tu número de teléfono o usuario.</li>
          <li>Los mensajes, fotos, audios y documentos que nos envíes, y nuestras respuestas.</li>
          <li>
            Lo que nos cuentes sobre tu consulta: localidad, vehículo de interés, forma de pago y si entregás un usado
            como parte de pago.
          </li>
        </ul>

        <h2>Para qué los usamos</h2>
        <ul>
          <li>Responder tus consultas sobre vehículos, financiación, postventa y repuestos.</li>
          <li>Pasar tu consulta a un asesor comercial de la sucursal que te corresponde, para que te contacte.</li>
          <li>Enviarte, como máximo, un mensaje de seguimiento sobre la consulta que nos hiciste.</li>
          <li>Mejorar la atención, revisando las consultas que el asistente no pudo responder.</li>
        </ul>
        <p>No vendemos ni alquilamos tus datos, y no los usamos para fines distintos de los que se detallan acá.</p>

        <h2>Con quién se comparten</h2>
        <p>
          Tus datos solo los ven las personas de Akar Automotores que atienden tu consulta. Para funcionar usamos
          servicios de terceros que los procesan por cuenta nuestra: Meta (WhatsApp, Instagram y Messenger), el
          servicio que nos permite responder automáticamente y el sistema donde guardamos las conversaciones.
        </p>

        <h2>Cuánto tiempo los guardamos</h2>
        <p>
          Mientras sean necesarios para atender tu consulta y hacer el seguimiento comercial, o hasta que nos pidas
          que los borremos.
        </p>

        <h2>Tus derechos</h2>
        <p>
          Podés pedir en cualquier momento ver, corregir o borrar tus datos, o que no te volvamos a contactar.
          Escribinos a <a href={`mailto:${CONTACTO}`}>{CONTACTO}</a> o decíselo directamente al asistente en la
          conversación. Respondemos dentro de los plazos de la Ley 25.326 de Protección de los Datos Personales.
        </p>
        <p>
          La Agencia de Acceso a la Información Pública, órgano de control de la Ley 25.326, atiende las denuncias y
          reclamos de quienes consideren que no se respetaron sus derechos.
        </p>

        <h2>Contacto</h2>
        <p>
          Akar Automotores · <a href={`mailto:${CONTACTO}`}>{CONTACTO}</a>
        </p>
      </article>
    </main>
  );
}
